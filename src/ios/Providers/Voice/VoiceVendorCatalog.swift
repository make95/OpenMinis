import Foundation

// MARK: - Per-instance voice vendor settings
//
// Parameters that belong to one configured provider instance rather than to a
// model entry: Fish Audio's native-TTS knobs and FineVoice's default emotion
// tag. The settings UI edits them; the vendor providers read them at synthesis
// time by `providerId` (the instance id). Stored as JSON in UserDefaults under
// `voiceVendorSettings.<instanceId>` — no secrets, so no Keychain.

struct VoiceVendorSettings: Codable, Equatable, Sendable {
    /// Fish native model header: "s2-pro" or "s1".
    var fishModel: String = "s2-pro"
    /// Fish prosody speed, 0.5...2.
    var fishSpeed: Double = 1.0
    /// Fish prosody volume (dB), -20...20.
    var fishVolume: Double = 0
    var fishTemperature: Double = 0.7
    var fishTopP: Double = 0.7
    /// Fish chunk_length, 100...300.
    var fishChunkLength: Int = 200
    var fishNormalize: Bool = true
    /// Fish latency: "normal", "balanced" or "low".
    var fishLatency: String = "normal"
    /// FineVoice default emotion tag (without brackets); empty = none. When
    /// set, synthesis prefixes "[emotion]" unless the text already starts
    /// with a "[" tag of its own.
    var fineVoiceEmotion: String = ""

    static let fishModels = ["s2-pro", "s1"]
    static let fishLatencies = ["normal", "balanced", "low"]

    init() {}

    /// Tolerant decode: a field added by a newer build, or missing from an
    /// older stored blob, falls back to its default instead of failing.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VoiceVendorSettings()
        fishModel = try c.decodeIfPresent(String.self, forKey: .fishModel) ?? d.fishModel
        fishSpeed = try c.decodeIfPresent(Double.self, forKey: .fishSpeed) ?? d.fishSpeed
        fishVolume = try c.decodeIfPresent(Double.self, forKey: .fishVolume) ?? d.fishVolume
        fishTemperature = try c.decodeIfPresent(Double.self, forKey: .fishTemperature) ?? d.fishTemperature
        fishTopP = try c.decodeIfPresent(Double.self, forKey: .fishTopP) ?? d.fishTopP
        fishChunkLength = try c.decodeIfPresent(Int.self, forKey: .fishChunkLength) ?? d.fishChunkLength
        fishNormalize = try c.decodeIfPresent(Bool.self, forKey: .fishNormalize) ?? d.fishNormalize
        fishLatency = try c.decodeIfPresent(String.self, forKey: .fishLatency) ?? d.fishLatency
        fineVoiceEmotion = try c.decodeIfPresent(String.self, forKey: .fineVoiceEmotion) ?? d.fineVoiceEmotion
    }

    /// Every value clamped to the range the vendor accepts, so a hand-edited
    /// or stale stored blob can never send an out-of-range request.
    var normalized: VoiceVendorSettings {
        var s = self
        if !Self.fishModels.contains(s.fishModel) { s.fishModel = "s2-pro" }
        s.fishSpeed = min(max(s.fishSpeed, 0.5), 2.0)
        s.fishVolume = min(max(s.fishVolume, -20), 20)
        s.fishTemperature = min(max(s.fishTemperature, 0), 1)
        s.fishTopP = min(max(s.fishTopP, 0), 1)
        s.fishChunkLength = min(max(s.fishChunkLength, 100), 300)
        if !Self.fishLatencies.contains(s.fishLatency) { s.fishLatency = "normal" }
        s.fineVoiceEmotion = s.fineVoiceEmotion.trimmingCharacters(in: .whitespacesAndNewlines)
        return s
    }

    static func storageKey(instanceId: String) -> String {
        "voiceVendorSettings.\(instanceId)"
    }

    /// The stored settings for an instance, or the defaults when none were
    /// saved (or the stored blob no longer decodes).
    static func load(instanceId: String, defaults: UserDefaults = .standard) -> VoiceVendorSettings {
        guard let data = defaults.data(forKey: storageKey(instanceId: instanceId)),
              let decoded = try? JSONDecoder().decode(VoiceVendorSettings.self, from: data) else {
            return VoiceVendorSettings()
        }
        return decoded.normalized
    }

    func save(instanceId: String, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(normalized) else { return }
        defaults.set(data, forKey: Self.storageKey(instanceId: instanceId))
    }
}

// MARK: - Catalog types

/// One voice in a vendor's library / the user's cloned voices, normalised
/// across Fish Audio and FineVoice for the picker UI. `id` is what a custom
/// model entry carries (Fish voice id / FineVoice voice name-or-id).
struct VoiceCatalogItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    /// Empty when the vendor sent none.
    let description: String
    /// Empty when the vendor sent none.
    let language: String
    let sampleURL: URL?
}

/// The result of starting (or polling) a voice clone.
struct VoiceCloneResult: Equatable, Sendable {
    /// Fish model `_id`, or the FineVoice model name.
    let id: String
    /// Vendor state string as reported ("training", "trained", ...), when present.
    let state: String?
}

/// Every failure of the catalog calls below, with a message the UI can show
/// as-is.
enum VoiceCatalogError: LocalizedError, Equatable {
    case missingAPIKey(vendor: String)
    case http(vendor: String, status: Int, message: String?)
    case invalidResponse(vendor: String, detail: String)
    case transport(vendor: String, message: String)

    var message: String {
        switch self {
        case .missingAPIKey(let vendor):
            return AppLocalized("Add an API key for \(vendor) first.",
                                comment: "Voice catalog: no API key configured for the vendor")
        case .http(let vendor, let status, let message):
            if let message, !message.isEmpty {
                return AppLocalized("\(vendor) request failed (HTTP \(status)): \(message)",
                                    comment: "Voice catalog HTTP error with the vendor's message")
            }
            return AppLocalized("\(vendor) request failed (HTTP \(status)).",
                                comment: "Voice catalog HTTP error")
        case .invalidResponse(let vendor, let detail):
            return AppLocalized("\(vendor) returned an unexpected response: \(detail)",
                                comment: "Voice catalog: response could not be read")
        case .transport(let vendor, let message):
            return AppLocalized("Could not reach \(vendor): \(message)",
                                comment: "Voice catalog: network failure")
        }
    }

    var errorDescription: String? { message }
}

// MARK: - VoiceVendorCatalog
//
// Voice-library listing, credit lookup and voice cloning for Fish Audio and
// FineVoice — the calls behind the provider detail UI. Pure logic + network:
// the caller passes the instance's base URL and the API key it read from the
// Keychain (nothing here touches the Keychain), plus the instance id so the
// request follows that instance's network route.
//
// Response parsing is deliberately defensive (several candidate keys per
// field, nested `data` envelopes unwrapped): these endpoints' exact envelopes
// are not pinned by captured replies, so a renamed wrapper must not empty the
// voice list.

enum VoiceVendorCatalog {

    // MARK: Base URL derivation

    /// The Fish native-API origin for an instance base URL: everything from
    /// the `/compat` segment on is dropped, so the template base
    /// `https://api.fish.audio/compat/v1` gives `https://api.fish.audio` and
    /// a user-edited host (or path prefix before `/compat`) is honoured.
    static func fishOrigin(fromBaseURL baseURL: String) -> String {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if let range = base.lowercased().range(of: "/compat") {
            base = String(base[..<range.lowerBound])
            while base.hasSuffix("/") { base.removeLast() }
        }
        return base.isEmpty ? "https://api.fish.audio" : base
    }

    /// The FineVoice API base: the configured base with any trailing `/v1`
    /// removed (the endpoints below carry their own `/v1/...` paths).
    static func fineVoiceBase(fromBaseURL baseURL: String) -> String {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.lowercased().hasSuffix("/v1") {
            base = String(base.dropLast(3))
            while base.hasSuffix("/") { base.removeLast() }
        }
        return base.isEmpty ? "https://apis.finevoice.ai" : base
    }

    // MARK: Fish Audio

    /// `GET {origin}/model?page_size=&page_number=&title=&self=` — the voice
    /// library, or only the account's own voices with `selfOnly`.
    static func fishVoices(key apiKey: String?, baseURL: String,
                           page: Int = 1, query title: String = "",
                           selfOnly: Bool = false,
                           providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "Fish Audio")
        var query: [(String, String)] = [("page_size", "50"),
                                         ("page_number", "\(max(1, page))")]
        if !title.isEmpty { query.append(("title", title)) }
        if selfOnly { query.append(("self", "true")) }
        let data = try await request(vendor: "Fish Audio", providerId: providerId,
                                     url: url(fishOrigin(fromBaseURL: baseURL) + "/model", query: query),
                                     method: "GET", apiKey: key)
        return try parseFishVoices(data)
    }

    /// `GET {origin}/wallet/self/api-credit` + `/wallet/self/package`. Both
    /// are tried; the call only fails when neither yields a readable figure
    /// (so one renamed endpoint does not hide the other number).
    static func fishCredit(key apiKey: String?, baseURL: String,
                           providerId: String? = nil) async throws -> String {
        let key = try requireKey(apiKey, vendor: "Fish Audio")
        let origin = fishOrigin(fromBaseURL: baseURL)
        var apiCredit: Double?
        var packageSummary: String?
        var firstError: VoiceCatalogError?
        do {
            let data = try await request(vendor: "Fish Audio", providerId: providerId,
                                         url: url(origin + "/wallet/self/api-credit", query: []),
                                         method: "GET", apiKey: key)
            apiCredit = parseFishAPICredit(data)
        } catch let e as VoiceCatalogError {
            firstError = e
        }
        do {
            let data = try await request(vendor: "Fish Audio", providerId: providerId,
                                         url: url(origin + "/wallet/self/package", query: []),
                                         method: "GET", apiKey: key)
            packageSummary = parseFishPackage(data)
        } catch let e as VoiceCatalogError {
            if firstError == nil { firstError = e }
        }
        var lines: [String] = []
        if let apiCredit {
            lines.append(AppLocalized("API credit: \(Self.formatNumber(apiCredit))",
                                      comment: "Fish Audio credit balance"))
        }
        if let packageSummary { lines.append(packageSummary) }
        guard !lines.isEmpty else {
            if let firstError { throw firstError }
            throw VoiceCatalogError.invalidResponse(vendor: "Fish Audio",
                                                    detail: "no credit figure in the wallet response")
        }
        return lines.joined(separator: "\n")
    }

    /// `POST {origin}/model` (multipart) — clone a voice from a local audio
    /// file. `transcript` is the text spoken in the clip, when known.
    static func fishClone(key apiKey: String?, baseURL: String,
                          title: String, fileURL: URL,
                          transcript: String? = nil,
                          providerId: String? = nil) async throws -> VoiceCloneResult {
        let key = try requireKey(apiKey, vendor: "Fish Audio")
        let audioData: Data
        do {
            audioData = try Data(contentsOf: fileURL)
        } catch {
            throw VoiceCatalogError.transport(
                vendor: "Fish Audio",
                message: AppLocalized("Could not read the audio file: \(error.localizedDescription)",
                                      comment: "Fish Audio clone: local file unreadable"))
        }
        let fileName = fileURL.lastPathComponent
        let boundary = "VoiceCatalogBoundary-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        field("type", "tts")
        field("title", title)
        field("train_mode", "fast")
        field("visibility", "private")
        field("enhance_audio_quality", "true")
        if let transcript, !transcript.isEmpty { field("texts", transcript) }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"voices\"; filename=\"\(fileName)\"\r\n")
        body.append("Content-Type: \(audioContentType(fileName: fileName))\r\n\r\n")
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n")
        let data = try await request(vendor: "Fish Audio", providerId: providerId,
                                     url: url(fishOrigin(fromBaseURL: baseURL) + "/model", query: []),
                                     method: "POST", apiKey: key, body: body,
                                     contentType: "multipart/form-data; boundary=\(boundary)")
        return try parseCloneResult(data, vendor: "Fish Audio", fallbackId: nil)
    }

    /// `GET {origin}/model/{id}` — training state of a cloned voice, as the
    /// vendor reports it (nil when the reply carries no state).
    static func fishModelState(key apiKey: String?, baseURL: String,
                               id: String,
                               providerId: String? = nil) async throws -> String? {
        let key = try requireKey(apiKey, vendor: "Fish Audio")
        let data = try await request(vendor: "Fish Audio", providerId: providerId,
                                     url: url(fishOrigin(fromBaseURL: baseURL) + "/model/" + pathEscaped(id),
                                              query: []),
                                     method: "GET", apiKey: key)
        return try parseCloneResult(data, vendor: "Fish Audio", fallbackId: id).state
    }

    // MARK: FineVoice

    /// `GET {base}/v1/voice/pagevoices?page=&limit=&language=` — one page of
    /// the voice library.
    static func fineVoices(key apiKey: String?, baseURL: String,
                           page: Int = 1,
                           language: String? = nil,
                           providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "FineVoice")
        var query: [(String, String)] = [("page", "\(max(1, page))"),
                                         ("limit", "50")]
        if let language, !language.isEmpty { query.append(("language", language)) }
        let data = try await request(vendor: "FineVoice", providerId: providerId,
                                     url: url(fineVoiceBase(fromBaseURL: baseURL) + "/v1/voice/pagevoices",
                                              query: query),
                                     method: "GET", apiKey: key)
        return try parseFineVoiceVoices(data)
    }

    /// `POST {base}/v1/voice/train` — clone a voice. FineVoice's API takes a
    /// remote `audioUrl` only (there is no local-file upload endpoint), so
    /// the caller supplies a URL the service can fetch.
    /// Returns the training state as reported, when the reply carries one.
    static func fineClone(key apiKey: String?, baseURL: String,
                          name: String, languageCode: String, gender: String,
                          audioURL: URL,
                          providerId: String? = nil) async throws -> String? {
        let key = try requireKey(apiKey, vendor: "FineVoice")
        let payload: [String: Any] = ["name": name, "languageCode": languageCode,
                                      "gender": gender, "audioUrl": audioURL.absoluteString]
        let data = try await request(vendor: "FineVoice", providerId: providerId,
                                     url: url(fineVoiceBase(fromBaseURL: baseURL) + "/v1/voice/train",
                                              query: []),
                                     method: "POST", apiKey: key,
                                     body: try JSONSerialization.data(withJSONObject: payload),
                                     contentType: "application/json")
        return try parseCloneResult(data, vendor: "FineVoice", fallbackId: name).state
    }

    /// `GET {base}/v1/models/{name}` — training state of a cloned voice, as
    /// the vendor reports it (nil when the reply carries no state).
    static func fineModelState(key apiKey: String?, baseURL: String,
                               name: String,
                               providerId: String? = nil) async throws -> String? {
        let key = try requireKey(apiKey, vendor: "FineVoice")
        let data = try await request(vendor: "FineVoice", providerId: providerId,
                                     url: url(fineVoiceBase(fromBaseURL: baseURL) + "/v1/models/" + pathEscaped(name),
                                              query: []),
                                     method: "GET", apiKey: key)
        return try parseCloneResult(data, vendor: "FineVoice", fallbackId: name).state
    }
}

// MARK: - Transport & defensive parsing

extension VoiceVendorCatalog {

    private static func requireKey(_ apiKey: String?, vendor: String) throws -> String {
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { throw VoiceCatalogError.missingAPIKey(vendor: vendor) }
        return key
    }

    private static func url(_ string: String, query: [(String, String)]) -> URL? {
        guard var components = URLComponents(string: string) else { return nil }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        }
        return components.url
    }

    private static func pathEscaped(_ segment: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
    }

    private static func audioContentType(fileName: String) -> String {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "wav": return "audio/wav"
        case "m4a": return "audio/x-m4a"
        case "aac": return "audio/aac"
        case "ogg": return "audio/ogg"
        case "flac": return "audio/flac"
        default: return "audio/mpeg"
        }
    }

    /// One Bearer-authenticated request on the instance's network route.
    /// Non-2xx, and a 2xx body carrying an `error` envelope, both throw with
    /// the vendor's own message when it sent one.
    private static func request(vendor: String, providerId: String?, url: URL?,
                                method: String, apiKey: String,
                                body: Data? = nil, contentType: String? = nil) async throws -> Data {
        guard let url else {
            throw VoiceCatalogError.invalidResponse(vendor: vendor, detail: "invalid base URL")
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let contentType { urlRequest.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        urlRequest.httpBody = body
        let tag = providerId.map { NetworkSessionFactory.tag(forProvider: $0) }
            ?? NetworkSessionFactory.ambientTag
        let session = NetworkSessionFactory.session("voice-catalog", tag: tag, make: {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 60
            return config
        })
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw VoiceCatalogError.transport(vendor: vendor, message: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw VoiceCatalogError.invalidResponse(vendor: vendor, detail: "non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw VoiceCatalogError.http(vendor: vendor, status: http.statusCode,
                                         message: errorMessage(in: data))
        }
        if let message = errorEnvelopeMessage(in: data) {
            throw VoiceCatalogError.http(vendor: vendor, status: http.statusCode, message: message)
        }
        return data
    }

    // MARK: JSON field picking

    private static func jsonValue(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data)
    }

    /// The vendor's error text, from any of the envelopes these APIs use:
    /// `{"error":{"code","message"}}`, `{"message":...}`, `{"detail":...}`,
    /// `{"msg":...}` (possibly nested under `data`).
    private static func errorMessage(in data: Data) -> String? {
        guard let obj = jsonValue(data) as? [String: Any] else { return nil }
        return errorMessage(inObject: obj)
    }

    private static func errorMessage(inObject obj: [String: Any]) -> String? {
        if let error = obj["error"] as? [String: Any] {
            let message = firstString(error, ["message", "msg", "detail"])
            let code = firstString(error, ["code", "type"])
            switch (code, message) {
            case let (code?, message?): return "\(code): \(message)"
            case let (nil, message?): return message
            case let (code?, nil): return code
            case (nil, nil): break
            }
        }
        if let error = obj["error"] as? String, !error.isEmpty { return error }
        if let message = firstString(obj, ["message", "msg", "detail", "errorMessage"]) {
            return message
        }
        if let data = obj["data"] as? [String: Any] { return errorMessage(inObject: data) }
        return nil
    }

    /// A 2xx body that still carries an `error` object is a failure wearing a
    /// success status; a bare `message` on a 2xx is not (listings carry one).
    private static func errorEnvelopeMessage(in data: Data) -> String? {
        guard let obj = jsonValue(data) as? [String: Any], obj["error"] != nil,
              !(obj["error"] is NSNull) else { return nil }
        return errorMessage(inObject: obj) ?? "unknown error"
    }

    private static func firstString(_ obj: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let value = obj[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let value = obj[key] as? NSNumber, !isBool(value) {
                return value.stringValue
            }
        }
        return nil
    }

    private static func firstNumber(_ obj: [String: Any], _ keys: [String]) -> Double? {
        for key in keys {
            if let value = obj[key] as? NSNumber, !isBool(value) { return value.doubleValue }
            if let value = obj[key] as? String, let number = Double(value) { return number }
        }
        return nil
    }

    private static func isBool(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    /// The row array of a listing response, wherever the envelope put it:
    /// the body itself, or under `data` / `items` / `list` / `records` /
    /// `results` / `voices` / `models` (one nesting level of `data`).
    private static func rows(in data: Data) -> [[String: Any]]? {
        func asRows(_ value: Any?) -> [[String: Any]]? {
            (value as? [Any])?.compactMap { $0 as? [String: Any] }
        }
        let keys = ["items", "list", "records", "results", "voices", "models", "data"]
        guard let value = jsonValue(data) else { return nil }
        if let rows = asRows(value) { return rows }
        guard let obj = value as? [String: Any] else { return nil }
        for key in keys {
            if let rows = asRows(obj[key]) { return rows }
        }
        if let inner = obj["data"] as? [String: Any] {
            for key in keys {
                if let rows = asRows(inner[key]) { return rows }
            }
        }
        return nil
    }

    /// The object a single-resource response describes: the body, or its
    /// `data` / `result` member.
    private static func resourceObject(in data: Data) -> [String: Any]? {
        guard let obj = jsonValue(data) as? [String: Any] else { return nil }
        for key in ["data", "result"] {
            if let inner = obj[key] as? [String: Any] { return inner }
        }
        return obj
    }

    private static func sampleURL(in obj: [String: Any]) -> URL? {
        if let raw = firstString(obj, ["sampleURL", "sampleUrl", "sample_url", "previewURL",
                                       "previewUrl", "preview_url", "audioURL", "audioUrl",
                                       "audio_url", "sample", "preview", "audio"]),
           let url = URL(string: raw), url.scheme != nil {
            return url
        }
        // Fish: samples: [{"audio": "<url>", "text": ...}] (or bare strings).
        if let samples = obj["samples"] as? [Any] {
            for sample in samples {
                if let raw = sample as? String, let url = URL(string: raw), url.scheme != nil {
                    return url
                }
                if let dict = sample as? [String: Any],
                   let raw = firstString(dict, ["audio", "url", "audioUrl", "audio_url"]),
                   let url = URL(string: raw), url.scheme != nil {
                    return url
                }
            }
        }
        return nil
    }

    private static func language(in obj: [String: Any]) -> String? {
        if let value = firstString(obj, ["language", "languageCode", "language_code", "lang"]) {
            return value
        }
        if let languages = obj["languages"] as? [Any] {
            for entry in languages {
                if let value = entry as? String, !value.isEmpty { return value }
                if let dict = entry as? [String: Any],
                   let value = firstString(dict, ["code", "language", "name"]) { return value }
            }
        }
        return nil
    }

    // MARK: Response parsers

    private static func parseFishVoices(_ data: Data) throws -> [VoiceCatalogItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "Fish Audio",
                                                    detail: "no voice list in the response")
        }
        return rows.compactMap { row in
            guard let id = firstString(row, ["_id", "id", "modelId", "model_id"]) else { return nil }
            return VoiceCatalogItem(
                id: id,
                title: firstString(row, ["title", "name"]) ?? id,
                description: firstString(row, ["description", "desc"]) ?? "",
                language: language(in: row) ?? "",
                sampleURL: sampleURL(in: row))
        }
    }

    private static func parseFineVoiceVoices(_ data: Data) throws -> [VoiceCatalogItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "FineVoice",
                                                    detail: "no voice list in the response")
        }
        return rows.compactMap { row in
            guard let id = firstString(row, ["id", "voiceId", "voice_id", "modelName",
                                             "model_name", "name", "title"]) else { return nil }
            return VoiceCatalogItem(
                id: id,
                title: firstString(row, ["title", "name", "voiceName", "voice_name"]) ?? id,
                description: firstString(row, ["description", "desc", "intro"]) ?? "",
                language: language(in: row) ?? "",
                sampleURL: sampleURL(in: row))
        }
    }

    private static func parseCloneResult(_ data: Data, vendor: String,
                                         fallbackId: String?) throws -> VoiceCloneResult {
        guard let obj = resourceObject(in: data) else {
            // A bare-string body is the id itself on some endpoints.
            if let raw = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty, raw.count <= 256 {
                return VoiceCloneResult(id: raw, state: nil)
            }
            if let fallbackId { return VoiceCloneResult(id: fallbackId, state: nil) }
            throw VoiceCatalogError.invalidResponse(vendor: vendor,
                                                    detail: "no voice id in the response")
        }
        let id = firstString(obj, ["_id", "id", "modelId", "model_id", "name", "modelName"]) ?? fallbackId
        guard let id else {
            throw VoiceCatalogError.invalidResponse(vendor: vendor,
                                                    detail: "no voice id in the response")
        }
        let state = firstString(obj, ["state", "status", "trainStatus", "train_status",
                                      "trainingStatus", "training_status"])
        return VoiceCloneResult(id: id, state: state)
    }

    private static func parseFishAPICredit(_ data: Data) -> Double? {
        let keys = ["credit", "credits", "apiCredit", "api_credit", "balance",
                    "amount", "available", "availableCredit", "remaining"]
        if let number = jsonValue(data) as? NSNumber, !isBool(number) { return number.doubleValue }
        guard let obj = resourceObject(in: data) else { return nil }
        if let value = firstNumber(obj, keys) { return value }
        // One more nesting level ({"data": {"wallet": {"credit": ...}}}).
        for value in obj.values {
            if let inner = value as? [String: Any], let found = firstNumber(inner, keys) {
                return found
            }
        }
        return nil
    }

    private static func parseFishPackage(_ data: Data) -> String? {
        guard let obj = resourceObject(in: data) else { return nil }
        var parts: [String] = []
        if let name = firstString(obj, ["packageName", "package_name", "planName", "plan_name",
                                        "name", "title", "plan", "package"]) {
            parts.append(name)
        }
        let figures: [(String, [String])] = [
            ("remaining", ["remaining", "remainingCredit", "remaining_credit", "balance", "credit"]),
            ("total", ["total", "totalCredit", "total_credit", "amount", "quota"]),
            ("used", ["used", "usedCredit", "used_credit"]),
        ]
        for (label, keys) in figures {
            if let value = firstNumber(obj, keys) {
                parts.append("\(label) \(formatNumber(value))")
            }
        }
        if let expires = firstString(obj, ["expiresAt", "expires_at", "expireAt", "expiry",
                                           "endAt", "end_at", "validUntil"]) {
            parts.append(AppLocalized("expires \(expires)", comment: "Fish Audio package expiry"))
        }
        guard !parts.isEmpty else { return nil }
        return AppLocalized("Package: \(parts.joined(separator: ", "))",
                            comment: "Fish Audio package summary")
    }

    private static func formatNumber(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

private extension Data {
    mutating func append(_ string: String) {
        if let data = string.data(using: .utf8) { append(data) }
    }
}
