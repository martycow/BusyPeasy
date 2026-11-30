import Foundation

// Language-model providers behind one protocol: OpenAI, Anthropic and LM Studio.
//
// Every request is built by a pure function that returns a `URLRequest`, so tests can check the URL,
// the headers and the body without a network. Keys are passed in by the caller (they live in the
// Keychain, see `AISettings`) and are never written to files or logs.

nonisolated enum AIProviderID: String, Codable, CaseIterable, Sendable, Identifiable {
    case openai, anthropic, lmstudio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openai: "OpenAI (ChatGPT)"
        case .anthropic: "Claude (Anthropic)"
        case .lmstudio: L("LM Studio (модель на этом Mac)")
        }
    }

    var shortTitle: String {
        switch self {
        case .openai: "OpenAI"
        case .anthropic: "Claude"
        case .lmstudio: "LM Studio"
        }
    }

    /// Only OpenAI has an endpoint that returns raster pictures.
    var makesImages: Bool { self == .openai }

    var needsKey: Bool { self != .lmstudio }
}

/// What went wrong, in words for the user: what happened and what to do about it.
nonisolated struct AIError: Error, Equatable, Sendable, LocalizedError {
    enum Kind: String, Sendable {
        case noKey, badKey, noAccess, quota, rateLimit, serverDown, modelMissing, modelNotLoaded
        case badRequest, refused, overloaded, timeout, offline, badAnswer, noImages, other
    }

    var kind: Kind
    /// What happened.
    var message: String
    /// What to do.
    var hint: String = ""
    /// The provider's own words, when it said something useful.
    var detail: String = ""

    var errorDescription: String? { hint.isEmpty ? message : message + " " + hint }

    /// Message, hint and the provider's words on separate lines.
    var fullText: String {
        var parts = [message]
        if !hint.isEmpty { parts.append(hint) }
        if !detail.isEmpty { parts.append(L("Ответ сервера: ") + detail) }
        return parts.joined(separator: "\n")
    }

    static func noKey(_ provider: AIProviderID) -> AIError {
        AIError(kind: .noKey, message: String(localized: "Нет ключа \(provider.shortTitle)."),
                hint: L("Откройте Настройки → ИИ и вставьте ключ API."))
    }

    /// Any error as an `AIError`. Cancellation is passed through unchanged by the callers.
    static func wrap(_ error: Error, provider: AIProviderID, baseURL: String = "") -> AIError {
        if let known = error as? AIError { return known }
        guard let url = error as? URLError else {
            return AIError(kind: .other, message: L("Запрос не удался."), detail: error.localizedDescription)
        }
        switch url.code {
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
            if provider == .lmstudio {
                return AIError(kind: .serverDown, message: String(localized: "LM Studio не отвечает по адресу \(baseURL)."),
                               hint: L("Откройте LM Studio, вкладка Developer, включите сервер (Start Server) и проверьте адрес в Настройках → ИИ."))
            }
            return AIError(kind: .offline, message: String(localized: "Не удалось связаться с \(provider.shortTitle)."), hint: L("Проверьте интернет и попробуйте ещё раз."))
        case .notConnectedToInternet, .networkConnectionLost, .internationalRoamingOff, .dataNotAllowed:
            if provider == .lmstudio {
                return AIError(kind: .serverDown, message: L("Связь с LM Studio оборвалась."),
                               hint: L("Проверьте, что сервер в LM Studio включён и модель не выгрузилась."))
            }
            return AIError(kind: .offline, message: L("Нет связи с интернетом."), hint: L("Проверьте подключение и попробуйте ещё раз."))
        case .timedOut:
            return AIError(kind: .timeout, message: String(localized: "\(provider.shortTitle) не ответил вовремя."),
                           hint: provider == .lmstudio ? L("Модель может долго загружаться в память. Попробуйте ещё раз или возьмите модель поменьше.") : L("Попробуйте ещё раз."))
        default:
            return AIError(kind: .other, message: String(localized: "Запрос к \(provider.shortTitle) не удался."), detail: url.localizedDescription)
        }
    }

    /// An HTTP error answer as words for the user.
    ///
    /// Error bodies:
    /// - OpenAI: `{"error": {"message", "type", "code"}}` — https://developers.openai.com/api/docs/guides/error-codes
    /// - Anthropic: `{"type": "error", "error": {"type", "message", "details": {"error_code"}}}` — https://platform.claude.com/docs/en/api/errors
    /// - LM Studio: the OpenAI shape, or `{"error": "text"}`.
    static func http(status: Int, body: Data, provider: AIProviderID, model: String = "") -> AIError {
        var text = "", type = "", code = ""
        if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            if let e = json["error"] as? [String: Any] {
                text = e["message"] as? String ?? ""
                type = e["type"] as? String ?? ""
                code = e["code"] as? String ?? ""
                if let details = e["details"] as? [String: Any], let c = details["error_code"] as? String { code = c }
            } else if let e = json["error"] as? String {
                text = e
            } else if let m = json["message"] as? String {
                text = m
            }
        }
        if text.isEmpty { text = String(String(data: body, encoding: .utf8)?.prefix(300) ?? "") }
        let detail = String(text.prefix(400))
        let lower = (text + " " + type + " " + code).lowercased()
        let name = provider.shortTitle

        if provider == .lmstudio {
            if lower.contains("no models loaded") || lower.contains("not loaded") || lower.contains("failed to load") || lower.contains("model unloaded") {
                return AIError(kind: .modelNotLoaded, message: L("В LM Studio не загружена модель."),
                               hint: L("Загрузите модель в LM Studio (вкладка Developer → Select a model to load) и повторите."), detail: detail)
            }
            if status == 404 || lower.contains("model") && (lower.contains("not found") || lower.contains("does not exist") || lower.contains("invalid model")) {
                return AIError(kind: .modelMissing, message: String(localized: "LM Studio не знает модель «\(model)»."),
                               hint: L("Обновите список моделей в Настройках → ИИ и выберите ту, что скачана."), detail: detail)
            }
            if status == 401 || status == 403 {
                return AIError(kind: .badKey, message: L("LM Studio требует токен."),
                               hint: L("В LM Studio включена проверка доступа. Вставьте токен в Настройках → ИИ или выключите её в Server Settings."), detail: detail)
            }
        }

        switch status {
        case 401:
            return AIError(kind: .badKey, message: String(localized: "\(name) не принял ключ."), hint: L("Проверьте ключ в Настройках → ИИ: он мог быть скопирован не целиком, отозван или просрочен."), detail: detail)
        case 402:
            return AIError(kind: .quota, message: String(localized: "На счёте \(name) нет денег."), hint: String(localized: "Пополните счёт на сайте \(name) и попробуйте ещё раз."), detail: detail)
        case 403:
            return AIError(kind: .noAccess, message: String(localized: "У ключа \(name) нет доступа к этой модели или функции."), hint: String(localized: "Выберите другую модель или проверьте права ключа на сайте \(name)."), detail: detail)
        case 404:
            return AIError(kind: .modelMissing, message: String(localized: "\(name) не знает модель «\(model)»."), hint: L("Обновите список моделей в Настройках → ИИ и выберите другую."), detail: detail)
        case 429:
            let money = ["insufficient_quota", "credit", "spend_limit", "usage_limit", "billing"].contains { lower.contains($0) }
            if money {
                return AIError(kind: .quota, message: String(localized: "На счёте \(name) закончились деньги или лимит."), hint: String(localized: "Пополните счёт или поднимите лимит на сайте \(name)."), detail: detail)
            }
            return AIError(kind: .rateLimit, message: String(localized: "\(name) просит подождать: слишком много запросов."), hint: L("Подождите минуту и попробуйте ещё раз."), detail: detail)
        case 400, 422:
            if lower.contains("model") && (lower.contains("not found") || lower.contains("does not exist") || lower.contains("not supported") || lower.contains("invalid model")) {
                return AIError(kind: .modelMissing, message: String(localized: "Модель «\(model)» не подходит для этого запроса."), hint: L("Выберите другую модель в Настройках → ИИ."), detail: detail)
            }
            if lower.contains("safety") || lower.contains("moderation") || lower.contains("content_policy") || lower.contains("policy") {
                return AIError(kind: .refused, message: String(localized: "\(name) отказался выполнять этот запрос."), hint: L("Измените описание и попробуйте ещё раз."), detail: detail)
            }
            if lower.contains("spend") || lower.contains("credit") || lower.contains("billing") {
                return AIError(kind: .quota, message: String(localized: "На счёте \(name) закончились деньги или лимит."), hint: String(localized: "Пополните счёт или поднимите лимит на сайте \(name)."), detail: detail)
            }
            return AIError(kind: .badRequest, message: String(localized: "\(name) не понял запрос."), hint: L("Попробуйте другую модель. Если не помогает, это ошибка в приложении."), detail: detail)
        case 500...599:
            return AIError(kind: .overloaded, message: String(localized: "Сервер \(name) сейчас не справляется (ошибка \(status))."), hint: L("Попробуйте ещё раз через минуту."), detail: detail)
        default:
            return AIError(kind: .other, message: String(localized: "\(name) ответил ошибкой \(status)."), detail: detail)
        }
    }
}

/// Sends one HTTP request. The real one is `URLSessionTransport`; tests use a stub.
nonisolated protocol AITransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

nonisolated struct URLSessionTransport: AITransport {
    static let shared = URLSessionTransport()

    /// No cache and no cookies: nothing about the requests is kept on disk.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 600
        config.timeoutIntervalForResource = 900
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

nonisolated struct AIModelInfo: Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    /// True for models that make pictures (OpenAI image models).
    var makesImages = false
}

nonisolated struct AIMessage: Equatable, Sendable {
    enum Role: String, Sendable { case user, assistant }
    var role: Role
    var text: String

    static func user(_ text: String) -> AIMessage { AIMessage(role: .user, text: text) }
    static func assistant(_ text: String) -> AIMessage { AIMessage(role: .assistant, text: text) }
}

nonisolated struct AITextRequest: Equatable, Sendable {
    var model: String
    var system: String = ""
    var messages: [AIMessage]
    /// Upper bound for the answer. Nil leaves it to the provider (LM Studio) or uses the provider's default here.
    var maxTokens: Int?
}

nonisolated struct AIImageRequest: Equatable, Sendable {
    var model: String
    var prompt: String
    /// "WIDTHxHEIGHT".
    var size: String
    /// "low", "medium", "high" or "auto".
    var quality: String = "low"
}

/// One provider of language models.
nonisolated protocol AIProvider: Sendable {
    var id: AIProviderID { get }
    /// Address shown in error messages.
    var baseURL: String { get }
    var transport: any AITransport { get }

    func modelsRequest() throws -> URLRequest
    func parseModels(_ data: Data) throws -> [AIModelInfo]

    func textRequest(_ request: AITextRequest) throws -> URLRequest
    func parseText(_ data: Data) throws -> String

    /// Throws `AIError(kind: .noImages)` for providers without an image endpoint.
    func imageRequest(_ request: AIImageRequest) throws -> URLRequest
    /// The picture's bytes, or the address to download them from.
    func parseImage(_ data: Data) throws -> AIImagePayload
}

nonisolated enum AIImagePayload: Equatable, Sendable {
    case data(Data)
    case url(URL)
}

nonisolated extension AIProvider {
    func imageRequest(_ request: AIImageRequest) throws -> URLRequest {
        throw AIError(kind: .noImages, message: String(localized: "\(id.shortTitle) не умеет отдавать готовые картинки."), hint: L("Выберите способ «По точкам» или OpenAI."))
    }

    func parseImage(_ data: Data) throws -> AIImagePayload {
        throw AIError(kind: .noImages, message: String(localized: "\(id.shortTitle) не умеет отдавать готовые картинки."), hint: L("Выберите способ «По точкам» или OpenAI."))
    }

    /// Sends a request and turns HTTP and network failures into `AIError`. Cancellation stays `CancellationError`.
    func perform(_ request: URLRequest, model: String = "") async throws -> Data {
        do {
            try Task.checkCancellation()
            let (data, response) = try await transport.send(request)
            try Task.checkCancellation()
            guard (200..<300).contains(response.statusCode) else {
                throw AIError.http(status: response.statusCode, body: data, provider: id, model: model)
            }
            return data
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw AIError.wrap(error, provider: id, baseURL: baseURL)
        }
    }

    func listModels() async throws -> [AIModelInfo] {
        try parseModels(try await perform(try modelsRequest()))
    }

    func text(_ request: AITextRequest) async throws -> String {
        try parseText(try await perform(try textRequest(request), model: request.model))
    }

    func image(_ request: AIImageRequest) async throws -> Data {
        let answer = try parseImage(try await perform(try imageRequest(request), model: request.model))
        switch answer {
        case .data(let data): return data
        case .url(let url):
            // Old image models answer with a short-lived link instead of the bytes.
            var download = URLRequest(url: url)
            download.timeoutInterval = 120
            return try await perform(download, model: request.model)
        }
    }
}

nonisolated enum AIJSON {
    static func body(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    static func object(_ data: Data, provider: AIProviderID) throws -> [String: Any] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError(kind: .badAnswer, message: String(localized: "\(provider.shortTitle) прислал ответ, который не удалось прочитать."), hint: L("Попробуйте ещё раз."),
                          detail: String(String(data: data, encoding: .utf8)?.prefix(200) ?? ""))
        }
        return json
    }

    /// "https://host/v1/" + "models" → URL. Throws a readable error for a broken address.
    static func url(_ base: String, _ path: String, provider: AIProviderID) throws -> URL {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let url = URL(string: trimmed + "/" + path), let scheme = url.scheme, scheme == "http" || scheme == "https", url.host != nil else {
            throw AIError(kind: .badRequest, message: String(localized: "Адрес «\(base)» не похож на адрес сервера."), hint: L("Он должен выглядеть как http://127.0.0.1:1234/v1. Исправьте его в Настройках → ИИ."))
        }
        return url
    }
}

// MARK: - OpenAI

/// OpenAI with an API key: text through Chat Completions, pictures through the Images API.
nonisolated struct OpenAIProvider: AIProvider {
    let id = AIProviderID.openai
    var apiKey: String
    var baseURL = "https://api.openai.com/v1"
    var transport: any AITransport = URLSessionTransport.shared

    static let defaultTextModel = "gpt-6.2-astra"
    static let defaultImageModel = "gpt-image-2.6-flare"

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, timeout: TimeInterval = 60) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw AIError.noKey(.openai) }
        var r = URLRequest(url: try AIJSON.url(baseURL, path, provider: id))
        r.httpMethod = method
        r.timeoutInterval = timeout
        r.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = AIJSON.body(body)
        }
        return r
    }

    /// GET /v1/models — https://developers.openai.com/api/reference/resources/models ("List models").
    /// Answer: `{"object": "list", "data": [{"id", "created", "owned_by"}]}`.
    func modelsRequest() throws -> URLRequest { try request("models") }

    func parseModels(_ data: Data) throws -> [AIModelInfo] {
        let json = try AIJSON.object(data, provider: id)
        let items = json["data"] as? [[String: Any]] ?? []
        let ids = items.compactMap { item -> (String, Int)? in
            guard let id = item["id"] as? String else { return nil }
            return (id, item["created"] as? Int ?? 0)
        }
        // The list has every kind of model (speech, embeddings…); keep the ones that chat or draw. Newest first.
        return ids.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.compactMap { id, _ in
            if Self.isImageModel(id) { return AIModelInfo(id: id, name: id, makesImages: true) }
            if Self.isTextModel(id) { return AIModelInfo(id: id, name: id) }
            return nil
        }
    }

    static func isImageModel(_ id: String) -> Bool {
        let s = id.lowercased()
        return s.hasPrefix("gpt-image") || s.hasPrefix("chatgpt-image") || s.hasPrefix("dall-e")
    }

    static func isTextModel(_ id: String) -> Bool {
        let s = id.lowercased()
        guard s.hasPrefix("gpt-") || s.hasPrefix("chatgpt-") || s.range(of: #"^o\d"#, options: .regularExpression) != nil else { return false }
        let other = ["image", "audio", "tts", "transcribe", "realtime", "whisper", "embedding", "moderation", "search", "instruct", "codex", "computer-use"]
        return !other.contains { s.contains($0) }
    }

    /// POST /v1/chat/completions — https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create
    /// Instructions go in a `developer` message (it replaced `system` for current models);
    /// the answer limit is `max_completion_tokens` (`max_tokens` is deprecated and counts reasoning too).
    /// No `temperature`: reasoning models reject it.
    func textRequest(_ request: AITextRequest) throws -> URLRequest {
        var messages: [[String: Any]] = []
        if !request.system.isEmpty { messages.append(["role": "developer", "content": request.system]) }
        messages += request.messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        let body: [String: Any] = ["model": request.model, "messages": messages, "max_completion_tokens": request.maxTokens ?? 16000]
        return try self.request("chat/completions", method: "POST", body: body, timeout: 300)
    }

    /// Answer: `{"choices": [{"message": {"content", "refusal"}, "finish_reason"}]}`.
    func parseText(_ data: Data) throws -> String {
        try OpenAIProvider.parseChat(data, provider: id)
    }

    static func parseChat(_ data: Data, provider: AIProviderID) throws -> String {
        let json = try AIJSON.object(data, provider: provider)
        guard let choice = (json["choices"] as? [[String: Any]])?.first, let message = choice["message"] as? [String: Any] else {
            throw AIError(kind: .badAnswer, message: String(localized: "\(provider.shortTitle) прислал ответ без текста."), hint: L("Попробуйте ещё раз."))
        }
        var text = message["content"] as? String ?? ""
        if text.isEmpty, let parts = message["content"] as? [[String: Any]] {
            text = parts.compactMap { $0["text"] as? String }.joined()
        }
        if text.isEmpty, let refusal = message["refusal"] as? String, !refusal.isEmpty {
            throw AIError(kind: .refused, message: String(localized: "\(provider.shortTitle) отказался выполнять этот запрос."), hint: L("Измените описание и попробуйте ещё раз."), detail: String(refusal.prefix(300)))
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cut = choice["finish_reason"] as? String == "length"
            throw AIError(kind: .badAnswer, message: cut ? L("Модель не уложилась в лимит ответа и ничего не написала.") : L("Модель прислала пустой ответ."),
                          hint: cut ? L("Возьмите модель без долгих рассуждений или размер поменьше.") : L("Попробуйте ещё раз или выберите другую модель."))
        }
        return text
    }

    /// POST /v1/images/generations — https://developers.openai.com/api/reference/resources/images ("Create image").
    /// `model` must be given. GPT image models always answer with base64 (`response_format` is not sent: they reject it).
    /// `size` is "WIDTHxHEIGHT": 1024x1024, 1536x1024, 1024x1536 everywhere; gpt-image-2 and later also take any size
    /// with both sides divisible by 16 and an aspect ratio between 1:3 and 3:1.
    func imageRequest(_ request: AIImageRequest) throws -> URLRequest {
        var body: [String: Any] = ["model": request.model, "prompt": request.prompt, "n": 1, "size": request.size]
        // dall-e models know only "standard"/"hd"; leave their default.
        if !request.model.lowercased().hasPrefix("dall-e"), request.quality != "auto" { body["quality"] = request.quality }
        return try self.request("images/generations", method: "POST", body: body, timeout: 600)
    }

    /// Answer: `{"data": [{"b64_json": "…"}]}`; retired models answer `{"data": [{"url": "…"}]}`.
    func parseImage(_ data: Data) throws -> AIImagePayload {
        let json = try AIJSON.object(data, provider: id)
        guard let first = (json["data"] as? [[String: Any]])?.first else {
            throw AIError(kind: .badAnswer, message: L("OpenAI не прислал картинку."), hint: L("Попробуйте ещё раз."))
        }
        if let b64 = first["b64_json"] as? String, let bytes = Data(base64Encoded: b64, options: .ignoreUnknownCharacters), !bytes.isEmpty {
            return .data(bytes)
        }
        if let link = first["url"] as? String, let url = URL(string: link) { return .url(url) }
        throw AIError(kind: .badAnswer, message: L("OpenAI не прислал картинку."), hint: L("Попробуйте ещё раз."))
    }
}

// MARK: - Anthropic

/// Claude with an API key. Text only: Claude does not return raster pictures.
nonisolated struct AnthropicProvider: AIProvider {
    let id = AIProviderID.anthropic
    var apiKey: String
    var baseURL = "https://api.anthropic.com/v1"
    var transport: any AITransport = URLSessionTransport.shared

    static let defaultTextModel = "claude-sonnet-5-5"
    /// https://platform.claude.com/docs/en/api/versioning
    static let apiVersion = "2026-10-21"

    /// Headers: the key as a bearer token (https://platform.claude.com/docs/en/manage-claude/authentication, "Create and use a key")
    /// and the required `anthropic-version`.
    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, timeout: TimeInterval = 60) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw AIError.noKey(.anthropic) }
        var r = URLRequest(url: try AIJSON.url(baseURL, path, provider: id))
        r.httpMethod = method
        r.timeoutInterval = timeout
        r.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        r.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = AIJSON.body(body)
        }
        return r
    }

    /// GET /v1/models — https://platform.claude.com/docs/en/api/models/list
    /// Answer: `{"data": [{"id", "display_name", …}], "has_more"}`, newest first. One page of 1000 is the whole list.
    func modelsRequest() throws -> URLRequest { try request("models?limit=1000") }

    func parseModels(_ data: Data) throws -> [AIModelInfo] {
        let json = try AIJSON.object(data, provider: id)
        return (json["data"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["id"] as? String else { return nil }
            return AIModelInfo(id: id, name: item["display_name"] as? String ?? id)
        }
    }

    /// POST /v1/messages — https://platform.claude.com/docs/en/api/messages
    /// Body: `model`, `max_tokens` (required), `system` (a string), `messages`.
    /// API version 2026-10-21 removed `temperature`, `top_p` and `top_k` (a request with them is a 400), so none is sent.
    func textRequest(_ request: AITextRequest) throws -> URLRequest {
        var body: [String: Any] = [
            "model": request.model,
            "max_tokens": request.maxTokens ?? 8000,
            "messages": request.messages.map { ["role": $0.role.rawValue, "content": $0.text] },
        ]
        if !request.system.isEmpty { body["system"] = request.system }
        return try self.request("messages", method: "POST", body: body, timeout: 300)
    }

    /// Answer: `{"content": [{"type": "text", "text": "…"}], "stop_reason"}`. Other block types (thinking) are skipped.
    func parseText(_ data: Data) throws -> String {
        let json = try AIJSON.object(data, provider: id)
        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        let stop = json["stop_reason"] as? String ?? ""
        if stop == "refusal" {
            throw AIError(kind: .refused, message: L("Claude отказался выполнять этот запрос."), hint: L("Измените описание и попробуйте ещё раз."))
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw AIError(kind: .badAnswer, message: stop == "max_tokens" ? L("Claude не уложился в лимит ответа и ничего не написал.") : L("Claude прислал пустой ответ."),
                          hint: L("Попробуйте ещё раз или выберите другую модель."))
        }
        return text
    }
}

// MARK: - LM Studio

/// A local model served by LM Studio through its OpenAI-compatible server. No key by default.
nonisolated struct LMStudioProvider: AIProvider {
    let id = AIProviderID.lmstudio
    var baseURL = LMStudioProvider.defaultURL
    /// Only when "Require Authentication" is on in LM Studio's server settings
    /// (https://lmstudio.ai/docs/developer/core/authentication).
    var token = ""
    var transport: any AITransport = URLSessionTransport.shared

    static let defaultURL = "http://127.0.0.1:1234/v1"
    /// Empty: the first model the server lists is used (a Qwen model when there is one). Local model names differ on every Mac.
    static let defaultTextModel = ""

    /// The model to use when the user has not picked one.
    static func preferred(in models: [AIModelInfo]) -> String? {
        (models.first { $0.id.lowercased().contains("qwen") } ?? models.first)?.id
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, timeout: TimeInterval = 15) throws -> URLRequest {
        var r = URLRequest(url: try AIJSON.url(baseURL, path, provider: id))
        r.httpMethod = method
        r.timeoutInterval = timeout
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = AIJSON.body(body)
        }
        return r
    }

    /// GET /v1/models — https://lmstudio.ai/docs/developer/openai-compat/models
    /// The models the server can see (all downloaded ones when just-in-time loading is on).
    func modelsRequest() throws -> URLRequest { try request("models") }

    func parseModels(_ data: Data) throws -> [AIModelInfo] {
        let json = try AIJSON.object(data, provider: id)
        return (json["data"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["id"] as? String, !id.lowercased().contains("embed") else { return nil }
            return AIModelInfo(id: id, name: id)
        }
    }

    /// POST /v1/chat/completions — https://lmstudio.ai/docs/developer/openai-compat/chat-completions
    /// Supported fields used here: `model`, `messages`, `temperature`, `max_tokens`, `stream`.
    /// A local model can take minutes to load and to answer, hence the long timeout.
    func textRequest(_ request: AITextRequest) throws -> URLRequest {
        var messages: [[String: Any]] = []
        if !request.system.isEmpty { messages.append(["role": "system", "content": request.system]) }
        messages += request.messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        var body: [String: Any] = ["model": request.model, "messages": messages, "temperature": 0.4, "stream": false]
        if let limit = request.maxTokens { body["max_tokens"] = limit }
        return try self.request("chat/completions", method: "POST", body: body, timeout: 900)
    }

    func parseText(_ data: Data) throws -> String {
        try OpenAIProvider.parseChat(data, provider: id)
    }
}
