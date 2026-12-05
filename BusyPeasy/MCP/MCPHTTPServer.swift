import Foundation
import Network
import Security

/// A small HTTP/1.1 server for MCP's "Streamable HTTP" transport: the client POSTs a JSON-RPC message to `/mcp`
/// and gets the JSON-RPC answer in the response body (no event streams: BusyPeasy never starts a conversation).
/// Every request needs `Authorization: Bearer <token>`. Runs on its own queue; tools are called on the main actor.
nonisolated final class MCPHTTPServer: @unchecked Sendable {
    typealias Handler = @Sendable (Data) async -> Data?

    static let maxRequest = 1 << 20

    let port: UInt16
    let token: String
    let localOnly: Bool
    private let handler: Handler
    private let queue = DispatchQueue(label: "dev.mooexe.busypeasy.mcp")
    private var listener: NWListener?
    /// Called with nil once the server listens, or with the error text when it cannot.
    var onState: (@Sendable (String?) -> Void)?

    init(port: UInt16, token: String, localOnly: Bool, handler: @escaping Handler) {
        self.port = port
        self.token = token
        self.localOnly = localOnly
        self.handler = handler
    }

    func start() throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw MCPToolError("Bad port \(port)") }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let listener: NWListener
        if localOnly {
            // bind to 127.0.0.1 only: nothing else in the network can even connect
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
            listener = try NWListener(using: params)
        } else {
            listener = try NWListener(using: params, on: nwPort)
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.onState?(nil)
            case .failed(let error):
                self?.onState?(error.localizedDescription)
                listener.cancel()
            default: break
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        if localOnly, case .hostPort(let host, _) = connection.endpoint, !Self.isLoopback(host) {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPRequest.parse(buffer) {
            case .incomplete:
                if buffer.count > Self.maxRequest { self.send(.text(413, "Request too large"), on: connection) }
                else if done || error != nil { connection.cancel() }
                else { self.receive(connection, buffer: buffer) }
            case .invalid(let status):
                self.send(.text(status, "Bad request"), on: connection)
            case .complete(let request):
                self.serve(request, on: connection)
            }
        }
    }

    private func serve(_ request: HTTPRequest, on connection: NWConnection) {
        if let answer = Self.precheck(request, token: token) {
            send(answer, on: connection)
            return
        }
        let handler = handler
        Task {
            let reply = await handler(request.body)
            self.send(reply.map { HTTPResponse(status: 200, contentType: "application/json", body: $0) } ?? HTTPResponse(status: 202), on: connection)
        }
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.serialized, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// Everything that is decided before a tool runs: path, method, origin, token. Nil = pass the body to MCP.
    static func precheck(_ request: HTTPRequest, token: String) -> HTTPResponse? {
        let path = request.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        if path == "/" && request.method == "GET" {
            return .text(200, "BusyPeasy MCP server. Send MCP requests with POST to /mcp.")
        }
        guard path == "/mcp" || path == "/mcp/" else { return .text(404, "Not found. The MCP endpoint is /mcp.") }
        if request.method == "OPTIONS" {
            var r = HTTPResponse(status: 204)
            r.headers["Allow"] = "POST, OPTIONS"
            return r
        }
        // a web page in a browser must not be able to drive the app (DNS rebinding): only local origins
        if let origin = request.headers["origin"], !isLocalOrigin(origin) { return .text(403, "Origin not allowed") }
        guard !token.isEmpty, let auth = request.headers["authorization"], auth.hasPrefix("Bearer "),
              constantTimeEqual(String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces), token) else {
            var r = HTTPResponse.text(401, "Missing or wrong token. Send Authorization: Bearer <token from BusyPeasy settings>.")
            r.headers["WWW-Authenticate"] = "Bearer"
            return r
        }
        guard request.method == "POST" else {
            var r = HTTPResponse.text(405, "Use POST. This server sends no event streams.")
            r.headers["Allow"] = "POST, OPTIONS"
            return r
        }
        return nil
    }

    static func isLocalOrigin(_ origin: String) -> Bool {
        if origin == "null" { return true }
        guard let host = URL(string: origin)?.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    static func isLoopback(_ host: NWEndpoint.Host) -> Bool {
        switch host {
        case .ipv4(let a): return a.isLoopback
        case .ipv6(let a): return a.isLoopback || a.asIPv4?.isLoopback == true
        case .name(let n, _): return n == "localhost"
        @unknown default: return false
        }
    }

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in x.indices { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    /// A new random token: 32 bytes, URL-safe base64.
    static func makeToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0..<32).map { _ in UInt8.random(in: 0...255) }
        }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

nonisolated struct HTTPRequest: Sendable {
    var method: String
    var path: String
    /// Names in lower case.
    var headers: [String: String]
    var body: Data

    enum Parse: Sendable {
        case incomplete
        case invalid(Int)
        case complete(HTTPRequest)
    }

    static func parse(_ data: Data) -> Parse {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid(400) }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count >= 2 else { return .invalid(400) }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true { return .invalid(411) }
        let length = Int(headers["content-length"] ?? "0") ?? -1
        guard length >= 0, length <= MCPHTTPServer.maxRequest else { return .invalid(length < 0 ? 400 : 413) }
        let bodyStart = end.upperBound
        guard data.count - (bodyStart - data.startIndex) >= length else { return .incomplete }
        let body = data[bodyStart..<(bodyStart + length)]
        return .complete(HTTPRequest(method: String(parts[0]).uppercased(), path: String(parts[1]), headers: headers, body: Data(body)))
    }
}

nonisolated struct HTTPResponse: Sendable {
    var status: Int
    var contentType = "text/plain; charset=utf-8"
    var headers: [String: String] = [:]
    var body = Data()

    init(status: Int, contentType: String = "text/plain; charset=utf-8", body: Data = Data()) {
        self.status = status
        self.contentType = contentType
        self.body = body
    }

    static func text(_ status: Int, _ text: String) -> HTTPResponse { HTTPResponse(status: status, body: Data((text + "\n").utf8)) }

    var serialized: Data {
        let reasons = [200: "OK", 202: "Accepted", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                       404: "Not Found", 405: "Method Not Allowed", 411: "Length Required", 413: "Payload Too Large"]
        var head = "HTTP/1.1 \(status) \(reasons[status] ?? "Status")\r\n"
        if !body.isEmpty || status == 200 { head += "Content-Type: \(contentType)\r\n" }
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n"
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) { head += "\(k): \(v)\r\n" }
        head += "\r\n"
        return Data(head.utf8) + body
    }
}
