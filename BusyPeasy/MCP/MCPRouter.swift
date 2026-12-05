import Foundation
import Observation

/// One action an MCP client (the Telegram bot Dictator, Claude, any agent) can call.
struct MCPTool {
    var name: String
    var title: String
    var description: String
    /// JSON Schema of the arguments (always an object).
    var input: JSONValue = ["type": "object", "properties": [:]]
    /// Only reads state: the client may call it without asking the user.
    var readOnly = false
    var run: @MainActor ([String: JSONValue]) async throws -> MCPToolResult

    var listing: JSONValue {
        [
            "name": .string(name),
            "title": .string(title),
            "description": .string(description),
            "inputSchema": input,
            "annotations": [
                "title": .string(title),
                "readOnlyHint": .bool(readOnly),
                "destructiveHint": false,
                "openWorldHint": false,
            ],
        ]
    }
}

/// What a tool gives back: text and pictures for the model, plus the same data as JSON when there is some.
struct MCPToolResult {
    var content: [JSONValue]
    var structured: JSONValue?
    var isError = false

    static func text(_ text: String) -> MCPToolResult { MCPToolResult(content: [["type": "text", "text": .string(text)]]) }

    /// `data` is shown to the model as JSON text and also sent as structured content.
    static func data(_ data: JSONValue, note: String? = nil) -> MCPToolResult {
        var content: [JSONValue] = []
        if let note { content.append(["type": "text", "text": .string(note)]) }
        content.append(["type": "text", "text": .string(data.text)])
        return MCPToolResult(content: content, structured: data.objectValue != nil ? data : nil)
    }

    static func image(png: Data, note: String) -> MCPToolResult {
        MCPToolResult(content: [
            ["type": "text", "text": .string(note)],
            ["type": "image", "data": .string(png.base64EncodedString()), "mimeType": "image/png"],
        ])
    }

    static func error(_ text: String) -> MCPToolResult {
        MCPToolResult(content: [["type": "text", "text": .string(text)]], isError: true)
    }

    var json: JSONValue {
        var out: [String: JSONValue] = ["content": .array(content), "isError": .bool(isError)]
        if let structured { out["structuredContent"] = structured }
        return .object(out)
    }
}

/// A tool failed in a way the caller can fix (bad name, missing argument). The text goes back to the model.
nonisolated struct MCPToolError: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Answers MCP (Model Context Protocol) messages: JSON-RPC 2.0 requests in, JSON-RPC responses out.
/// Transport-free, so tests can talk to it directly; `MCPHTTPServer` carries it over HTTP.
@Observable
final class MCPRouter {
    static let shared = MCPRouter(tools: MCPTools.all)

    /// Newest first. The answer to `initialize` is the client's version when we know it, otherwise the newest.
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    @ObservationIgnored let tools: [MCPTool]
    /// Last calls, newest first, for the settings screen.
    private(set) var log: [String] = []

    init(tools: [MCPTool]) { self.tools = tools }

    /// Nil when nothing must be sent back (notifications, responses).
    func handle(_ data: Data) async -> Data? {
        guard let message = JSONValue.decode(data) else {
            return Self.errorReply(id: .null, code: -32700, message: "Parse error: the body is not JSON").encoded()
        }
        if case .array(let batch) = message {
            var replies: [JSONValue] = []
            for item in batch { if let reply = await respond(to: item) { replies.append(reply) } }
            return replies.isEmpty ? nil : JSONValue.array(replies).encoded()
        }
        return await respond(to: message)?.encoded()
    }

    func respond(to message: JSONValue) async -> JSONValue? {
        guard let object = message.objectValue else {
            return Self.errorReply(id: .null, code: -32600, message: "Invalid Request: expected a JSON object")
        }
        guard let method = object["method"]?.stringValue else {
            // a response to a request we never send, or an empty object
            if object["result"] != nil || object["error"] != nil { return nil }
            return Self.errorReply(id: object["id"] ?? .null, code: -32600, message: "Invalid Request: no method")
        }
        let params = object["params"]?.objectValue ?? [:]
        guard let id = object["id"], id != .null else {
            return nil // notification: notifications/initialized, notifications/cancelled, …
        }
        do {
            let result = try await call(method, params: params)
            return ["jsonrpc": "2.0", "id": id, "result": result]
        } catch let error as RPCError {
            return Self.errorReply(id: id, code: error.code, message: error.message)
        } catch {
            return Self.errorReply(id: id, code: -32603, message: error.localizedDescription)
        }
    }

    private func call(_ method: String, params: [String: JSONValue]) async throws -> JSONValue {
        switch method {
        case "initialize":
            let asked = params["protocolVersion"]?.stringValue ?? ""
            let version = Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0]
            let client = params["clientInfo"]?["name"]?.stringValue ?? "?"
            note("connected: \(client)")
            return [
                "protocolVersion": .string(version),
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": [
                    "name": "busypeasy",
                    "title": "BusyPeasy",
                    "version": .string(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"),
                ],
                "instructions": .string(Self.instructions),
            ]
        case "ping":
            return [:]
        case "tools/list":
            return ["tools": .array(tools.map(\.listing))]
        case "tools/call":
            guard let name = params["name"]?.stringValue else { throw RPCError(code: -32602, message: "Missing tool name") }
            guard let tool = tools.first(where: { $0.name == name }) else {
                throw RPCError(code: -32602, message: "Unknown tool: \(name)")
            }
            let arguments = params["arguments"]?.objectValue ?? [:]
            let result: MCPToolResult
            do {
                result = try await tool.run(arguments)
            } catch {
                result = .error(error.localizedDescription)
            }
            note("\(name)\(result.isError ? " ✗" : "")")
            return result.json
        case "resources/list":
            return ["resources": []]
        case "resources/templates/list":
            return ["resourceTemplates": []]
        case "prompts/list":
            return ["prompts": []]
        case "logging/setLevel":
            return [:]
        default:
            throw RPCError(code: -32601, message: "Method not found: \(method)")
        }
    }

    static let instructions = """
        BusyPeasy controls a BUSY Bar (a 72×16 LED desk display with a speaker, a status LED and a focus timer) and \
        the room's Govee lamps. Call get_status first to see what is going on. Names of pages, lamps, groups, rooms, \
        scenes, sounds and rules can be passed as shown by the list_* tools; ids work too. Colors are #RRGGBB or a \
        name: white, red, orange, yellow, green, mint, cyan, blue, indigo, purple, pink, gray, amber. Keep bar \
        messages short: about 12 characters fit without scrolling.
        """

    private func note(_ text: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        log.insert("\(stamp)  \(text)", at: 0)
        if log.count > 30 { log.removeLast(log.count - 30) }
    }

    nonisolated static func errorReply(id: JSONValue, code: Int, message: String) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]]
    }
}

nonisolated struct RPCError: Error {
    var code: Int
    var message: String
}
