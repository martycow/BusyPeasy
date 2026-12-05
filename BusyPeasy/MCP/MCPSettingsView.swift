import SwiftUI

/// Settings → "Управление": the MCP server that lets the Telegram bot Dictator and other agents control the app.
struct MCPSettingsView: View {
    private let module = MCPModule.shared
    @State private var showToken = false

    var body: some View {
        @Bindable var module = module
        Form {
            Section("MCP-сервер") {
                Toggle("Разрешить управление через MCP", isOn: $module.enabled)
                StatusDot(text: module.status, color: module.running ? .green : .secondary)
                Text("Telegram-бот Dictator, Claude и другие ИИ-агенты смогут показывать сообщения на баре, листать страницы, управлять светом, звуком и таймером BUSY. Работает, пока BusyPeasy запущен.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Подключение") {
                LabeledContent("Адрес") {
                    HStack {
                        Text(verbatim: module.endpoint).textSelection(.enabled).monospaced()
                        Button("Скопировать") { module.copy(module.endpoint) }
                    }
                }
                LabeledContent("Токен") {
                    HStack {
                        Text(verbatim: showToken ? module.token : String(repeating: "•", count: 12)).textSelection(.enabled).monospaced().lineLimit(1)
                        Button(showToken ? "Скрыть" : "Показать") { showToken.toggle() }
                        Button("Скопировать") { module.copy(module.token) }
                    }
                }
                Button("Создать новый токен") { module.regenerateToken() }
                    .help("Старый токен перестанет работать: клиентам нужно будет дать новый.")
                TextField("Порт", value: $module.port, format: .number.grouping(.never))
                Toggle("Доступ из локальной сети", isOn: $module.allowNetwork)
                Text("Включите, только если бот работает на другом компьютере или Raspberry Pi. Без этого сервер принимает запросы только с этого Mac. Токен нужен всегда.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Настройка клиента") {
                Button("Скопировать настройки для клиента") { module.copy(module.clientConfig) }
                Text("JSON в формате mcpServers: подходит для Claude Desktop, Cursor, OpenClaw и других клиентов MCP. Как подключить Dictator — в docs/MCP.md.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Последние вызовы") {
                MCPCallLog()
            }
        }
        .formStyle(.grouped)
    }
}

/// The list of recent calls, in its own view so that new calls rebuild only this part.
private struct MCPCallLog: View {
    private let router = MCPRouter.shared

    var body: some View {
        if router.log.isEmpty {
            Text("Пока ничего.").foregroundStyle(.secondary)
        } else {
            ForEach(Array(router.log.prefix(8).enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(.caption.monospaced())
            }
        }
    }
}
