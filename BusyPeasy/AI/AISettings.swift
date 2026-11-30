import Foundation
import Observation

/// The user's AI choices: keys (Keychain), the LM Studio address, picked models, remembered model lists.
///
/// Keys are read from the Keychain once, when the settings are first needed, and kept in memory;
/// everything else is in UserDefaults under "ai.*".
@Observable
final class AISettings {
    static let shared = AISettings()

    nonisolated static let openAIKeyName = "ai.openai.key"
    nonisolated static let anthropicKeyName = "ai.anthropic.key"
    nonisolated static let lmStudioTokenName = "ai.lmstudio.key"

    var openAIKey: String { didSet { if openAIKey != oldValue { Keychain.set(Self.openAIKeyName, openAIKey) } } }
    var anthropicKey: String { didSet { if anthropicKey != oldValue { Keychain.set(Self.anthropicKeyName, anthropicKey) } } }
    /// Optional: only when LM Studio is set to require a token.
    var lmStudioToken: String { didSet { if lmStudioToken != oldValue { Keychain.set(Self.lmStudioTokenName, lmStudioToken) } } }

    var lmStudioURL: String { didSet { defaults.set(lmStudioURL, forKey: "ai.lmstudio.url") } }

    /// Picked text model per provider. Empty = the provider's default.
    private(set) var textModels: [AIProviderID: String] = [:]
    /// Picked OpenAI image model.
    var imageModel: String { didSet { defaults.set(imageModel, forKey: "ai.model.image.openai") } }

    /// Model lists as last loaded, so the pickers work before the next refresh.
    private(set) var models: [AIProviderID: [AIModelInfo]] = [:]
    private(set) var loadingModels: Set<AIProviderID> = []

    /// Provider used for pictures and for widgets.
    var pictureProvider: AIProviderID { didSet { defaults.set(pictureProvider.rawValue, forKey: "ai.provider.picture") } }
    var widgetProvider: AIProviderID { didSet { defaults.set(widgetProvider.rawValue, forKey: "ai.provider.widget") } }

    /// Result of the last "Проверить" per provider.
    struct Check: Equatable {
        var ok: Bool
        var text: String
    }
    private(set) var checks: [AIProviderID: Check] = [:]
    private(set) var checking: Set<AIProviderID> = []

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored var transport: any AITransport = URLSessionTransport.shared

    private init() {
        openAIKey = Keychain.get(Self.openAIKeyName) ?? ""
        anthropicKey = Keychain.get(Self.anthropicKeyName) ?? ""
        lmStudioToken = Keychain.get(Self.lmStudioTokenName) ?? ""
        lmStudioURL = defaults.string(forKey: "ai.lmstudio.url") ?? LMStudioProvider.defaultURL
        imageModel = defaults.string(forKey: "ai.model.image.openai") ?? OpenAIProvider.defaultImageModel
        pictureProvider = AIProviderID(rawValue: defaults.string(forKey: "ai.provider.picture") ?? "") ?? .openai
        widgetProvider = AIProviderID(rawValue: defaults.string(forKey: "ai.provider.widget") ?? "") ?? .openai
        for id in AIProviderID.allCases {
            textModels[id] = defaults.string(forKey: "ai.model.text.\(id.rawValue)") ?? ""
            let ids = defaults.stringArray(forKey: "ai.models.\(id.rawValue)") ?? []
            let names = defaults.dictionary(forKey: "ai.models.names.\(id.rawValue)") as? [String: String] ?? [:]
            models[id] = ids.map { AIModelInfo(id: $0, name: names[$0] ?? $0, makesImages: id == .openai && OpenAIProvider.isImageModel($0)) }
        }
        // The first time, prefer a provider that is ready to use.
        if defaults.string(forKey: "ai.provider.picture") == nil, let ready = AIProviderID.allCases.first(where: { isConfigured($0) && $0.needsKey }) {
            pictureProvider = ready
            widgetProvider = ready
        }
    }

    // MARK: Models

    static func defaultTextModel(_ id: AIProviderID) -> String {
        switch id {
        case .openai: OpenAIProvider.defaultTextModel
        case .anthropic: AnthropicProvider.defaultTextModel
        case .lmstudio: LMStudioProvider.defaultTextModel
        }
    }

    /// The text model to use: the user's pick, else the default. May be empty for LM Studio ("first in the list").
    func textModel(_ id: AIProviderID) -> String {
        let picked = textModels[id] ?? ""
        return picked.isEmpty ? Self.defaultTextModel(id) : picked
    }

    func setTextModel(_ model: String, for id: AIProviderID) {
        textModels[id] = model
        defaults.set(model, forKey: "ai.model.text.\(id.rawValue)")
    }

    /// The image model to use: the user's pick, else the default (the field may be left empty).
    var resolvedImageModel: String {
        let picked = imageModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return picked.isEmpty ? OpenAIProvider.defaultImageModel : picked
    }

    func textModelList(_ id: AIProviderID) -> [AIModelInfo] { (models[id] ?? []).filter { !$0.makesImages } }
    var imageModelList: [AIModelInfo] { (models[.openai] ?? []).filter(\.makesImages) }

    /// The model for a text request. For LM Studio without a pick, asks the server which models it has.
    func resolvedTextModel(_ id: AIProviderID) async throws -> String {
        let model = textModel(id)
        if !model.isEmpty { return model }
        var list = textModelList(id)
        if list.isEmpty {
            list = try await provider(id).listModels()
            remember(list, for: id)
        }
        guard let pick = LMStudioProvider.preferred(in: list) else {
            throw AIError(kind: .modelNotLoaded, message: L("В LM Studio нет ни одной модели."), hint: L("Скачайте модель в LM Studio (например, Qwen) и загрузите её."))
        }
        return pick
    }

    private func remember(_ list: [AIModelInfo], for id: AIProviderID) {
        models[id] = list
        defaults.set(list.map(\.id), forKey: "ai.models.\(id.rawValue)")
        defaults.set(Dictionary(list.map { ($0.id, $0.name) }) { a, _ in a }, forKey: "ai.models.names.\(id.rawValue)")
    }

    // MARK: Providers

    func isConfigured(_ id: AIProviderID) -> Bool {
        switch id {
        case .openai: !openAIKey.isEmpty
        case .anthropic: !anthropicKey.isEmpty
        case .lmstudio: !lmStudioURL.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    func provider(_ id: AIProviderID) -> any AIProvider {
        switch id {
        case .openai: OpenAIProvider(apiKey: openAIKey.trimmingCharacters(in: .whitespacesAndNewlines), transport: transport)
        case .anthropic: AnthropicProvider(apiKey: anthropicKey.trimmingCharacters(in: .whitespacesAndNewlines), transport: transport)
        case .lmstudio: LMStudioProvider(baseURL: lmStudioURL, token: lmStudioToken.trimmingCharacters(in: .whitespacesAndNewlines), transport: transport)
        }
    }

    /// Loads the model list. Returns the error text for the user, or nil.
    @discardableResult
    func refreshModels(_ id: AIProviderID) async -> AIError? {
        guard !loadingModels.contains(id) else { return nil }
        loadingModels.insert(id)
        defer { loadingModels.remove(id) }
        do {
            remember(try await provider(id).listModels(), for: id)
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            return AIError.wrap(error, provider: id, baseURL: lmStudioURL)
        }
    }

    /// Forgets the last check's answer (the key, the address or the list changed since).
    func clearCheck(_ id: AIProviderID) { checks[id] = nil }

    /// One cheap call (the model list) that proves the key or the server works, and says so in plain words.
    func check(_ id: AIProviderID) async {
        guard !checking.contains(id) else { return }
        checking.insert(id)
        checks[id] = nil
        defer { checking.remove(id) }
        if let error = await refreshModels(id) {
            checks[id] = Check(ok: false, text: error.fullText)
            return
        }
        checks[id] = Check(ok: true, text: Self.checkText(id, models: models[id] ?? [], textModel: textModel(id), imageModel: resolvedImageModel))
    }

    /// What a successful check means, in plain words.
    nonisolated static func checkText(_ id: AIProviderID, models: [AIModelInfo], textModel: String, imageModel: String) -> String {
        let text = models.filter { !$0.makesImages }
        var lines: [String] = []
        switch id {
        case .openai, .anthropic:
            lines.append(String(localized: "Ключ работает. Моделей для текста: \(text.count)."))
            if id == .openai {
                let images = models.filter(\.makesImages)
                lines.append(images.isEmpty ? L("Моделей для картинок у этого ключа нет: рисовать получится только способом «По точкам».")
                                            : String(localized: "Моделей для картинок: \(images.count)."))
                if !images.isEmpty, !images.contains(where: { $0.id == imageModel }) {
                    lines.append(String(localized: "Выбранной модели для картинок «\(imageModel)» в списке нет — выберите другую."))
                }
            }
            if !text.contains(where: { $0.id == textModel }) {
                lines.append(String(localized: "Выбранной модели «\(textModel)» в списке нет — выберите другую."))
            }
            lines.append(L("Хватит ли денег на счёте, станет ясно при первом запросе."))
        case .lmstudio:
            if text.isEmpty {
                lines.append(L("Сервер LM Studio отвечает, но моделей в нём нет. Скачайте модель в LM Studio (например, Qwen)."))
            } else {
                lines.append(String(localized: "Сервер LM Studio отвечает. Моделей: \(text.count)."))
                if textModel.isEmpty {
                    lines.append(String(localized: "Будет использована «\(LMStudioProvider.preferred(in: text) ?? "")»."))
                } else if !text.contains(where: { $0.id == textModel }) {
                    lines.append(String(localized: "Выбранной модели «\(textModel)» в списке нет — выберите другую."))
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
