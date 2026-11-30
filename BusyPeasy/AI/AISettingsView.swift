import SwiftUI

/// The AI part of the Settings window: keys, the LM Studio address, models, and a check per provider.
struct AISettingsView: View {
    @Bindable private var settings = AISettings.shared
    /// Why a model list could not be loaded, per provider.
    @State private var listErrors: [AIProviderID: String] = [:]

    var body: some View {
        Form {
            Section {
                Picker("Картинки рисует", selection: $settings.pictureProvider) {
                    ForEach(AIProviderID.allCases) { Text($0.title).tag($0) }
                }
                Picker("Виджеты придумывает", selection: $settings.widgetProvider) {
                    ForEach(AIProviderID.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Кто работает")
            } footer: {
                Text("Ключи хранятся в Связке ключей macOS, а не в файлах приложения. Картинку из файла можно превратить в точки и без ИИ: «ИИ-студия → Импорт».")
            }

            Section {
                SecureField("Ключ API", text: $settings.openAIKey, prompt: Text("sk-…"))
                modelField("Модель для текста", text: textModel(.openai), placeholder: OpenAIProvider.defaultTextModel,
                           list: settings.textModelList(.openai))
                modelField("Модель для картинок", text: $settings.imageModel, placeholder: OpenAIProvider.defaultImageModel,
                           list: settings.imageModelList)
                tools(.openai)
            } header: {
                Text(AIProviderID.openai.title)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Войти через подписку ChatGPT (Plus, Pro) нельзя: OpenAI не разрешает сторонним программам пользоваться ею. Нужен ключ API — он создаётся отдельно и оплачивается отдельно от подписки.")
                    Text("Без ключа: сделайте картинку в приложении ChatGPT, сохраните файл и перетащите его в «ИИ-студия → Импорт».")
                    Link("Создать ключ на platform.openai.com", destination: URL(string: "https://platform.openai.com/api-keys")!)
                }
            }

            Section {
                SecureField("Ключ API", text: $settings.anthropicKey, prompt: Text("sk-ant-…"))
                modelField("Модель", text: textModel(.anthropic), placeholder: AnthropicProvider.defaultTextModel,
                           list: settings.textModelList(.anthropic))
                tools(.anthropic)
            } header: {
                Text(AIProviderID.anthropic.title)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Claude не выдаёт картинки файлом, поэтому рисует способом «По точкам» — пишет картинку как таблицу цветов. Виджеты придумывает как обычно.")
                    Link("Создать ключ на platform.claude.com", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                }
            }

            Section {
                TextField("Адрес сервера", text: $settings.lmStudioURL, prompt: Text(LMStudioProvider.defaultURL))
                    .autocorrectionDisabled()
                SecureField("Токен (если включён в LM Studio)", text: $settings.lmStudioToken, prompt: Text("обычно не нужен"))
                modelField("Модель", text: textModel(.lmstudio), placeholder: "первая подходящая из списка",
                           list: settings.textModelList(.lmstudio))
                HStack {
                    tools(.lmstudio)
                    if settings.lmStudioURL != LMStudioProvider.defaultURL {
                        Button("Вернуть обычный адрес") { settings.lmStudioURL = LMStudioProvider.defaultURL }
                    }
                }
            } header: {
                Text(AIProviderID.lmstudio.title)
            } footer: {
                Text("Модель работает на этом Mac, ключ и интернет не нужны. В LM Studio скачайте модель (например, Qwen), откройте вкладку Developer и включите сервер (Start Server). Локальные модели рисуют по точкам; маленькие значки им удаются лучше, чем картинки на весь экран.")
            }
        }
        .formStyle(.grouped)
        .task { await loadMissingLists() }
    }

    // MARK: Pieces

    private func textModel(_ id: AIProviderID) -> Binding<String> {
        Binding(get: { settings.textModels[id] ?? "" },
                set: { settings.setTextModel($0.trimmingCharacters(in: .whitespacesAndNewlines), for: id) })
    }

    /// A model name that can be typed, with a menu of the models the provider listed. Empty = the default in the placeholder.
    private func modelField(_ title: String, text: Binding<String>, placeholder: String, list: [AIModelInfo]) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, text: text, prompt: Text(placeholder))
                    .labelsHidden()
                    .autocorrectionDisabled()
                    .frame(minWidth: 200)
                Menu {
                    if list.isEmpty {
                        Text("Список не загружен. Нажмите «Обновить список моделей».")
                    }
                    ForEach(list) { item in
                        Button(item.name == item.id ? item.id : "\(item.name) — \(item.id)") { text.wrappedValue = item.id }
                    }
                    Divider()
                    Button("По умолчанию (\(placeholder))") { text.wrappedValue = "" }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Выбрать модель из списка")
            }
        }
    }

    /// "Проверить", "Обновить список моделей" and what they answered.
    @ViewBuilder private func tools(_ id: AIProviderID) -> some View {
        let busy = settings.checking.contains(id) || settings.loadingModels.contains(id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button("Проверить") {
                    listErrors[id] = nil
                    Task { await settings.check(id) }
                }
                .help("Один недорогой запрос: список моделей. Показывает, работает ли ключ или сервер.")
                Button("Обновить список моделей", systemImage: "arrow.clockwise") { refresh(id) }
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                let count = (settings.models[id] ?? []).count
                if count > 0 { Text("Моделей в списке: \(count)").font(.callout).foregroundStyle(.secondary) }
            }
            .disabled(busy || !settings.isConfigured(id))
            if !settings.isConfigured(id) {
                Text(id.needsKey ? "Вставьте ключ, чтобы проверить и загрузить модели." : "Укажите адрес сервера.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let check = settings.checks[id] {
                Label(check.text, systemImage: check.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(check.ok ? .green : .red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let error = listErrors[id] {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func refresh(_ id: AIProviderID) {
        listErrors[id] = nil
        settings.clearCheck(id)
        Task { listErrors[id] = await settings.refreshModels(id)?.fullText }
    }

    /// The first time the window opens: fill the model menus of the providers that have a key. LM Studio is asked only on request.
    private func loadMissingLists() async {
        for id in AIProviderID.allCases where id.needsKey && settings.isConfigured(id) && (settings.models[id] ?? []).isEmpty {
            await settings.refreshModels(id)
        }
    }
}
