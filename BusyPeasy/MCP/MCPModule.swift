import AppKit
import Foundation
import Observation

/// Lets MCP clients control the app: the Telegram bot Dictator, Claude Desktop, Claude Code or any other agent.
/// Off by default. The server listens on 127.0.0.1 (or the local network, if the user allows it) and needs a token.
@Observable
final class MCPModule {
    static let shared = MCPModule()
    static let defaultPort = 7429

    var enabled: Bool = UserDefaults.standard.bool(forKey: "mcp.enabled") {
        didSet { if enabled != oldValue { UserDefaults.standard.set(enabled, forKey: "mcp.enabled"); restart() } }
    }
    var port: Int = UserDefaults.standard.object(forKey: "mcp.port") as? Int ?? MCPModule.defaultPort {
        didSet {
            if port != oldValue {
                UserDefaults.standard.set(port, forKey: "mcp.port")
                restart()
            }
        }
    }
    /// Listen on every network interface, not only 127.0.0.1 (for a bot that runs on another computer).
    var allowNetwork: Bool = UserDefaults.standard.bool(forKey: "mcp.network") {
        didSet { if allowNetwork != oldValue { UserDefaults.standard.set(allowNetwork, forKey: "mcp.network"); restart() } }
    }
    private(set) var token: String = Keychain.get("mcp.token") ?? ""
    private(set) var running = false
    private(set) var status = L("Выключено.")

    @ObservationIgnored private var server: MCPHTTPServer?

    static func start() { shared.start() }
    static func stop() { shared.stop() }

    /// The address a client connects to.
    var endpoint: String {
        let host = allowNetwork ? ProcessInfo.processInfo.hostName : "127.0.0.1"
        return "http://\(host):\(port)/mcp"
    }

    func start() {
        guard enabled, server == nil, !ScreenEngine.isUnderTest else { return }
        guard (1024...65535).contains(port) else { status = L("Порт должен быть от 1024 до 65535."); return }
        if token.isEmpty { regenerateToken(restart: false) }
        let server = MCPHTTPServer(port: UInt16(port), token: token, localOnly: !allowNetwork) { data in await MCPModule.route(data) }
        server.onState = { error in Task { @MainActor in MCPModule.shared.serverChanged(error) } }
        do {
            try server.start()
            self.server = server
            status = L("Запускается…")
        } catch {
            status = String(localized: "Не получилось запустить сервер: \(error.localizedDescription)")
        }
    }

    func stop() {
        server?.stop()
        server = nil
        if running { running = false }
        status = L("Выключено.")
    }

    func restart() {
        stop()
        start()
    }

    func regenerateToken(restart again: Bool = true) {
        token = MCPHTTPServer.makeToken()
        Keychain.set("mcp.token", token)
        if again, enabled { restart() }
    }

    /// Settings for a client that reads the common `mcpServers` JSON (Claude Desktop, Cursor, OpenClaw and others).
    var clientConfig: String {
        """
        {
          "mcpServers": {
            "busypeasy": {
              "type": "http",
              "url": "\(endpoint)",
              "headers": { "Authorization": "Bearer \(token)" }
            }
          }
        }
        """
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func serverChanged(_ error: String?) {
        guard server != nil else { return }
        if let error {
            running = false
            server?.stop()
            server = nil
            status = String(localized: "Сервер остановился: \(error). Возможно, порт занят другой программой — выберите другой.")
        } else {
            running = true
            status = allowNetwork ? L("Работает, доступен из локальной сети.") : L("Работает, доступен только с этого Mac.")
        }
    }

    static func route(_ data: Data) async -> Data? {
        await MCPRouter.shared.handle(data)
    }
}
