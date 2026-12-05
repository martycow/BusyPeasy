import Foundation
import Testing
@testable import BusyPeasy

@MainActor
struct MCPTests {
    private func ask(_ router: MCPRouter, _ json: String) async -> JSONValue? {
        guard let data = await router.handle(Data(json.utf8)) else { return nil }
        return JSONValue.decode(data)
    }

    private var echoRouter: MCPRouter {
        MCPRouter(tools: [
            MCPTool(name: "echo", title: "Echo", description: "Says it back.",
                    input: MCPTools.schema(["text": MCPTools.str("What to say.")], required: ["text"])) { args in
                try .text(MCPTools.required(args, "text"))
            },
        ])
    }

    @Test func jsonValueRoundTrip() throws {
        let text = #"{"a":1,"b":2.5,"c":"x","d":[true,null],"e":{"f":"g"}}"#
        let value = try #require(JSONValue.decode(Data(text.utf8)))
        #expect(value["a"] == .int(1))
        #expect(value["b"]?.doubleValue == 2.5)
        #expect(value["d"] == [true, nil])
        #expect(JSONValue.decode(value.encoded()) == value)
        #expect(JSONValue.string("on").boolValue == true)
        #expect(JSONValue.string("42").intValue == 42)
    }

    @Test func initializeNegotiatesVersion() async throws {
        let router = echoRouter
        let known = try #require(await ask(router, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1"}}}"#))
        #expect(known["id"] == .int(1))
        #expect(known["result"]?["protocolVersion"] == "2025-06-18")
        #expect(known["result"]?["capabilities"]?["tools"] != nil)
        #expect(known["result"]?["serverInfo"]?["name"] == "busypeasy")
        let unknown = try #require(await ask(router, #"{"jsonrpc":"2.0","id":"x","method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#))
        #expect(unknown["id"] == "x")
        #expect(unknown["result"]?["protocolVersion"]?.stringValue == MCPRouter.protocolVersions[0])
    }

    @Test func notificationsGetNoAnswer() async {
        #expect(await echoRouter.handle(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)) == nil)
    }

    @Test func toolsListAndCall() async throws {
        let router = echoRouter
        let list = try #require(await ask(router, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        guard case .array(let tools)? = list["result"]?["tools"] else { Issue.record("no tools"); return }
        #expect(tools.count == 1)
        #expect(tools[0]["name"] == "echo")
        #expect(tools[0]["inputSchema"]?["type"] == "object")

        let call = try #require(await ask(router, #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"text":"привет"}}}"#))
        #expect(call["result"]?["isError"] == false)
        #expect(call["result"]?["content"] == [["type": "text", "text": "привет"]])

        // a tool that fails answers with isError, not a protocol error, so the model can read why
        let bad = try #require(await ask(router, #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"echo","arguments":{}}}"#))
        #expect(bad["result"]?["isError"] == true)

        let unknown = try #require(await ask(router, #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"nope"}}"#))
        #expect(unknown["error"]?["code"] == .int(-32602))
        #expect(router.log.first?.contains("echo") == true)
    }

    @Test func protocolErrors() async throws {
        let router = echoRouter
        let parse = try #require(await ask(router, "{not json"))
        #expect(parse["error"]?["code"] == .int(-32700))
        let method = try #require(await ask(router, #"{"jsonrpc":"2.0","id":6,"method":"nope/nope"}"#))
        #expect(method["error"]?["code"] == .int(-32601))
        let ping = try #require(await ask(router, #"{"jsonrpc":"2.0","id":7,"method":"ping"}"#))
        #expect(ping["result"] == [:])
    }

    @Test func builtinToolsAreWellFormed() {
        let tools = MCPTools.all
        #expect(Set(tools.map(\.name)).count == tools.count)
        for tool in tools {
            #expect(tool.name.range(of: "^[a-z_]+$", options: .regularExpression) != nil, "\(tool.name)")
            #expect(tool.listing["inputSchema"]?["type"] == "object", "\(tool.name)")
            #expect(!tool.description.isEmpty)
        }
    }

    @Test func nameMatching() {
        let items = [("1", "Гостиная"), ("2", "Kitchen"), ("3", "Kids room")]
        #expect(MCPTools.match("2", in: items, id: { $0.0 }, name: { $0.1 })?.1 == "Kitchen")
        #expect(MCPTools.match("гостиная", in: items, id: { $0.0 }, name: { $0.1 })?.0 == "1")
        #expect(MCPTools.match("kit", in: items, id: { $0.0 }, name: { $0.1 })?.0 == "2")
        #expect(MCPTools.match("k", in: items, id: { $0.0 }, name: { $0.1 }) == nil) // two names start with k
    }

    @Test func httpParsing() {
        let body = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        let raw = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer abc\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        guard case .complete(let request) = HTTPRequest.parse(Data(raw.utf8)) else { Issue.record("not parsed"); return }
        #expect(request.method == "POST")
        #expect(request.path == "/mcp")
        #expect(request.headers["authorization"] == "Bearer abc")
        #expect(request.body == Data(body.utf8))
        guard case .incomplete = HTTPRequest.parse(Data(raw.dropLast(3).utf8)) else { Issue.record("should wait for the rest"); return }
    }

    @Test func httpChecks() {
        func request(_ method: String = "POST", _ path: String = "/mcp", _ headers: [String: String]) -> HTTPRequest {
            HTTPRequest(method: method, path: path, headers: headers, body: Data())
        }
        let token = "secret"
        #expect(MCPHTTPServer.precheck(request([:]), token: token)?.status == 401)
        #expect(MCPHTTPServer.precheck(request(["authorization": "Bearer wrong"]), token: token)?.status == 401)
        #expect(MCPHTTPServer.precheck(request(["authorization": "Bearer secret"]), token: token) == nil)
        #expect(MCPHTTPServer.precheck(request(["authorization": "Bearer secret"]), token: "")?.status == 401)
        #expect(MCPHTTPServer.precheck(request("GET", "/mcp", ["authorization": "Bearer secret"]), token: token)?.status == 405)
        #expect(MCPHTTPServer.precheck(request("POST", "/other", ["authorization": "Bearer secret"]), token: token)?.status == 404)
        #expect(MCPHTTPServer.precheck(request(["authorization": "Bearer secret", "origin": "https://evil.example"]), token: token)?.status == 403)
        #expect(MCPHTTPServer.precheck(request(["authorization": "Bearer secret", "origin": "http://localhost:3000"]), token: token) == nil)
        #expect(MCPHTTPServer.makeToken().count >= 40)
    }
}
