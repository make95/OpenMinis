import Foundation
import Security

// MARK: - Per-instance voice vendor settings
//
// Parameters that belong to one configured provider instance rather than to a
// model entry: Fish Audio's native-TTS knobs, FineVoice's default emotion
// tag, and the per-vendor synthesis parameters of ElevenLabs, Azure, MiniMax,
// OpenAI (and OpenAI-shaped relays), Xiaomi MiMo, Alibaba Bailian and Doubao.
// The settings UI edits them; the vendor providers read them at synthesis
// time by `providerId` (the instance id). Stored as JSON in UserDefaults under
// `voiceVendorSettings.<instanceId>` — no secrets, so no Keychain. (The MiMo
// voice-clone sample is the user's own audio, base64 in the same blob; the UI
// caps it at `mimoCloneSampleMaxBytes` decoded.)

struct VoiceVendorSettings: Codable, Equatable, Sendable {
    /// Fish native model header ("s3-pro", "s2.1-pro", "s2-pro", "drama-3",
    /// "s1", or a manually entered official model id).
    /// [batch21-F] Default is the free model: a fresh Fish instance must
    /// speak without API credit (the paid defaults read as "no credit"
    /// failures on a package-only account).
    var fishModel: String = "s2.1-pro-free"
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

    /// OpenAI speech model sent with every voice entry on the instance.
    var openAIModel: String = "gpt-4o-mini-tts"
    /// OpenAI `instructions` (gpt-4o-mini-tts only); empty = none.
    var openAIInstructions: String = ""
    /// ElevenLabs `model_id`.
    var elevenModel: String = "eleven_multilingual_v2"
    /// ElevenLabs voice_settings.speed, 0.7...1.2.
    var elevenSpeed: Double = 1.0
    /// ElevenLabs voice_settings.stability, 0...1.
    var elevenStability: Double = 0.5
    /// ElevenLabs voice_settings.similarity_boost, 0...1.
    var elevenSimilarity: Double = 0.75
    /// ElevenLabs voice_settings.style, 0...1 (0 = not sent; v2/v3 only).
    var elevenStyle: Double = 0
    /// ElevenLabs voice_settings.use_speaker_boost (sent only when off,
    /// the vendor default being on).
    var elevenSpeakerBoost: Bool = true
    /// Azure SSML prosody rate multiplier, 0.5...2 (1 = normal).
    var azureRate: Double = 1.0
    /// Azure SSML prosody pitch in semitones, -12...12 (0 = not sent).
    var azurePitch: Double = 0
    /// Azure SSML prosody volume percent, -50...50 (0 = not sent).
    var azureVolume: Double = 0
    /// Azure mstts:express-as style; empty = none. Only voices whose
    /// StyleList names the style accept it.
    var azureStyle: String = ""
    /// MiniMax voice_setting.emotion; empty = the vendor default.
    var minimaxEmotion: String = ""
    /// MiniMax voice_setting.pitch, -12...12 semitones.
    var minimaxPitch: Int = 0
    /// MiniMax speech model override; empty = the model entry's own model
    /// (or speech-2.8-hd for a voice entry).
    var minimaxModel: String = ""
    /// MiniMax voice_setting.speed baseline, 0.5...2 (multiplies with the
    /// per-request playback speed).
    var minimaxSpeed: Double = 1.0
    /// MiniMax voice_setting.vol, (0, 10] (1 = normal).
    var minimaxVol: Double = 1.0
    /// Doubao req_params.speech_rate, -50...100 (100 ≈ 2×, -50 ≈ 0.5×).
    var doubaoSpeechRate: Int = 0
    /// Doubao req_params.loudness_rate, -50...100.
    var doubaoLoudnessRate: Int = 0
    /// Doubao X-Api-Resource-Id override ("seed-tts-2.0", "seed-tts-1.0",
    /// "seed-icl-2.0", "seed-icl-1.0"); empty = match the speaker.
    var doubaoModel: String = ""
    /// Doubao req_params.emotion; empty = none. Only multi-emotion
    /// speakers accept it.
    var doubaoEmotion: String = ""
    /// Doubao req_params.emotion_scale, 1...5 (sent with an emotion).
    var doubaoEmotionScale: Int = 4
    /// MiMo style instruction (the user-turn prompt); empty = none.
    var mimoStyleInstruction: String = ""
    /// MiMo voice-design description (mimo-v2.5-tts-voicedesign).
    var mimoVoiceDesign: String = ""
    /// MiMo TTS model override; empty = match the entry (preset voice,
    /// voice-design or voice-clone model).
    var mimoModel: String = ""
    /// MiMo voice-clone sample audio, base64 (mimo-v2.5-tts-voiceclone);
    /// empty = none. Decoded size is capped at `mimoCloneSampleMaxBytes`.
    var mimoCloneSampleBase64: String = ""
    /// Alibaba Bailian speech model override; empty = match the voice's
    /// version (cosyvoice-v2 for the library's _v2 voices).
    var alibabaModel: String = ""
    /// Alibaba Bailian voice override for model entries; empty = the
    /// model's matched system voice. No UI row (the library picks voices);
    /// carried so saving settings never drops a value set elsewhere.
    var alibabaVoice: String = ""
    /// Deepgram speak speed baseline, 0.5...1.5 (multiplies with the
    /// per-request speed; clamped to the model's own range at synthesis).
    var deepgramSpeed: Double = 1.0
    /// Deepgram Flux expressivity, -2...2 (0 = not sent; Flux only).
    var deepgramExpressivity: Int = 0
    /// iFlytek business.speed / volume / pitch, 0...100 (50 = normal).
    var xunfeiSpeed: Int = 50
    var xunfeiVolume: Int = 50
    var xunfeiPitch: Int = 50
    /// [batch21-B] Speech models the user typed in by hand (model picker /
    /// model-availability test). Kept per instance so they stay listed —
    /// and swipe-deletable — instead of vanishing once another model is
    /// picked. For vendors whose voice IS the model (FineVoice, Azure,
    /// Deepgram, iFlytek) these are the manually entered voice-model ids
    /// the test page offers.
    var manualModels: [String] = []
    /// [batch21-B] Built-in / online model ids the user swipe-deleted from
    /// the model picker. Hiding (not forgetting) keeps the deletion
    /// reversible from the picker's restore row, and the availability
    /// test still lists the official defaults.
    var hiddenModels: [String] = []

    /// Fish TTS engine models (docs.fish.audio, verified 2027-01-01).
    /// Fish has no engine-model list endpoint — GET /model lists voices —
    /// so this is the fixed official list, plus manual entry in the UI.
    /// Free models first (the default `s2.1-pro-free` at the top), then
    /// the paid ones newest-first. [batch21-F]
    static let fishModels = ["s2.1-pro-free", "s3-pro-free", "s3-pro",
                             "s2.1-pro", "s2-pro", "drama-3", "s1"]
    static let fishLatencies = ["normal", "balanced", "low"]
    static let openAIModels = ["gpt-4o-mini-tts", "tts-1", "tts-1-hd"]
    static let elevenModels = ["eleven_multilingual_v2", "eleven_flash_v2_5",
                               "eleven_turbo_v2_5", "eleven_v3",
                               "eleven_flash_v2", "eleven_turbo_v2"]
    /// MiniMax emotions the picker offers ("" = vendor default).
    static let minimaxEmotions = ["", "happy", "sad", "angry", "fearful",
                                  "disgusted", "surprised", "neutral",
                                  "calm", "fluent", "whisper"]
    /// Alibaba models the picker offers ("" = match the voice).
    static let alibabaModels = ["", "cosyvoice-v2", "cosyvoice-v3-flash",
                                "cosyvoice-v3-plus", "cosyvoice-v3.5-flash",
                                "cosyvoice-v3.5-plus"]
    /// MiniMax speech models (the t2a_v2 `model` enum; MiniMax publishes
    /// no speech-model list endpoint). "" = the entry's own model.
    static let minimaxModels = ["", "speech-2.8-hd", "speech-2.8-turbo",
                                "speech-2.6-hd", "speech-2.6-turbo",
                                "speech-02-hd", "speech-02-turbo",
                                "speech-01-hd", "speech-01-turbo"]
    /// Doubao resource ids ("" = match the speaker). Doubao publishes no
    /// model list endpoint; the resource is the model version.
    static let doubaoModels = ["", "seed-tts-2.0", "seed-tts-1.0",
                               "seed-icl-2.0", "seed-icl-1.0"]
    /// Doubao emotions the picker offers ("" = none).
    static let doubaoEmotions = ["", "happy", "sad", "angry", "surprised",
                                 "fear", "hate", "excited", "coldness",
                                 "neutral", "chat", "warm"]
    /// MiMo TTS models ("" = match the entry).
    static let mimoModels = ["", "mimo-v2.5-tts", "mimo-v2.5-tts-voicedesign",
                             "mimo-v2.5-tts-voiceclone"]
    /// Azure speaking styles the picker offers ("" = none). A style only
    /// works on voices whose StyleList includes it.
    static let azureStyles = ["", "cheerful", "sad", "angry", "excited",
                              "friendly", "hopeful", "shouting", "whispering",
                              "terrified", "unfriendly", "gentle", "serious",
                              "depressed", "embarrassed", "disgruntled",
                              "fearful", "lyrical", "poetry-reading"]
    /// 10 MB decoded: MiMo's documented sample ceiling, and as much as a
    /// UserDefaults JSON blob should ever carry.
    static let mimoCloneSampleMaxBytes = 10 * 1024 * 1024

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
        openAIModel = try c.decodeIfPresent(String.self, forKey: .openAIModel) ?? d.openAIModel
        openAIInstructions = try c.decodeIfPresent(String.self, forKey: .openAIInstructions) ?? d.openAIInstructions
        elevenModel = try c.decodeIfPresent(String.self, forKey: .elevenModel) ?? d.elevenModel
        elevenSpeed = try c.decodeIfPresent(Double.self, forKey: .elevenSpeed) ?? d.elevenSpeed
        elevenStability = try c.decodeIfPresent(Double.self, forKey: .elevenStability) ?? d.elevenStability
        elevenSimilarity = try c.decodeIfPresent(Double.self, forKey: .elevenSimilarity) ?? d.elevenSimilarity
        azureRate = try c.decodeIfPresent(Double.self, forKey: .azureRate) ?? d.azureRate
        minimaxEmotion = try c.decodeIfPresent(String.self, forKey: .minimaxEmotion) ?? d.minimaxEmotion
        minimaxPitch = try c.decodeIfPresent(Int.self, forKey: .minimaxPitch) ?? d.minimaxPitch
        doubaoSpeechRate = try c.decodeIfPresent(Int.self, forKey: .doubaoSpeechRate) ?? d.doubaoSpeechRate
        doubaoLoudnessRate = try c.decodeIfPresent(Int.self, forKey: .doubaoLoudnessRate) ?? d.doubaoLoudnessRate
        mimoStyleInstruction = try c.decodeIfPresent(String.self, forKey: .mimoStyleInstruction) ?? d.mimoStyleInstruction
        mimoVoiceDesign = try c.decodeIfPresent(String.self, forKey: .mimoVoiceDesign) ?? d.mimoVoiceDesign
        mimoCloneSampleBase64 = try c.decodeIfPresent(String.self, forKey: .mimoCloneSampleBase64) ?? d.mimoCloneSampleBase64
        alibabaModel = try c.decodeIfPresent(String.self, forKey: .alibabaModel) ?? d.alibabaModel
        alibabaVoice = try c.decodeIfPresent(String.self, forKey: .alibabaVoice) ?? d.alibabaVoice
        elevenStyle = try c.decodeIfPresent(Double.self, forKey: .elevenStyle) ?? d.elevenStyle
        elevenSpeakerBoost = try c.decodeIfPresent(Bool.self, forKey: .elevenSpeakerBoost) ?? d.elevenSpeakerBoost
        azurePitch = try c.decodeIfPresent(Double.self, forKey: .azurePitch) ?? d.azurePitch
        azureVolume = try c.decodeIfPresent(Double.self, forKey: .azureVolume) ?? d.azureVolume
        azureStyle = try c.decodeIfPresent(String.self, forKey: .azureStyle) ?? d.azureStyle
        minimaxModel = try c.decodeIfPresent(String.self, forKey: .minimaxModel) ?? d.minimaxModel
        minimaxSpeed = try c.decodeIfPresent(Double.self, forKey: .minimaxSpeed) ?? d.minimaxSpeed
        minimaxVol = try c.decodeIfPresent(Double.self, forKey: .minimaxVol) ?? d.minimaxVol
        doubaoModel = try c.decodeIfPresent(String.self, forKey: .doubaoModel) ?? d.doubaoModel
        doubaoEmotion = try c.decodeIfPresent(String.self, forKey: .doubaoEmotion) ?? d.doubaoEmotion
        doubaoEmotionScale = try c.decodeIfPresent(Int.self, forKey: .doubaoEmotionScale) ?? d.doubaoEmotionScale
        mimoModel = try c.decodeIfPresent(String.self, forKey: .mimoModel) ?? d.mimoModel
        deepgramSpeed = try c.decodeIfPresent(Double.self, forKey: .deepgramSpeed) ?? d.deepgramSpeed
        deepgramExpressivity = try c.decodeIfPresent(Int.self, forKey: .deepgramExpressivity) ?? d.deepgramExpressivity
        xunfeiSpeed = try c.decodeIfPresent(Int.self, forKey: .xunfeiSpeed) ?? d.xunfeiSpeed
        xunfeiVolume = try c.decodeIfPresent(Int.self, forKey: .xunfeiVolume) ?? d.xunfeiVolume
        xunfeiPitch = try c.decodeIfPresent(Int.self, forKey: .xunfeiPitch) ?? d.xunfeiPitch
        manualModels = try c.decodeIfPresent([String].self, forKey: .manualModels) ?? d.manualModels
        hiddenModels = try c.decodeIfPresent([String].self, forKey: .hiddenModels) ?? d.hiddenModels
    }

    /// Every value clamped to the range the vendor accepts, so a hand-edited
    /// or stale stored blob can never send an out-of-range request.
    var normalized: VoiceVendorSettings {
        var s = self
        // Free-form like the other model ids: a manually entered official
        // model (or a future one) must survive a settings save.
        s.fishModel = s.fishModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.fishModel.isEmpty { s.fishModel = "s2.1-pro-free" }
        s.fishSpeed = min(max(s.fishSpeed, 0.5), 2.0)
        s.fishVolume = min(max(s.fishVolume, -20), 20)
        s.fishTemperature = min(max(s.fishTemperature, 0), 1)
        s.fishTopP = min(max(s.fishTopP, 0), 1)
        s.fishChunkLength = min(max(s.fishChunkLength, 100), 300)
        if !Self.fishLatencies.contains(s.fishLatency) { s.fishLatency = "normal" }
        s.fineVoiceEmotion = s.fineVoiceEmotion.trimmingCharacters(in: .whitespacesAndNewlines)
        // Model ids stay free-form (a relay may name its own), only blank
        // falls back to the default.
        s.openAIModel = s.openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.openAIModel.isEmpty { s.openAIModel = "gpt-4o-mini-tts" }
        s.openAIInstructions = s.openAIInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        s.elevenModel = s.elevenModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.elevenModel.isEmpty { s.elevenModel = "eleven_multilingual_v2" }
        s.elevenSpeed = min(max(s.elevenSpeed, 0.7), 1.2)
        s.elevenStability = min(max(s.elevenStability, 0), 1)
        s.elevenSimilarity = min(max(s.elevenSimilarity, 0), 1)
        s.azureRate = min(max(s.azureRate, 0.5), 2.0)
        s.minimaxEmotion = s.minimaxEmotion.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !Self.minimaxEmotions.contains(s.minimaxEmotion) { s.minimaxEmotion = "" }
        s.minimaxPitch = min(max(s.minimaxPitch, -12), 12)
        s.doubaoSpeechRate = min(max(s.doubaoSpeechRate, -50), 100)
        s.doubaoLoudnessRate = min(max(s.doubaoLoudnessRate, -50), 100)
        s.mimoStyleInstruction = s.mimoStyleInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        s.mimoVoiceDesign = s.mimoVoiceDesign.trimmingCharacters(in: .whitespacesAndNewlines)
        s.mimoCloneSampleBase64 = Self.normalizedCloneSample(s.mimoCloneSampleBase64)
        s.alibabaModel = s.alibabaModel.trimmingCharacters(in: .whitespacesAndNewlines)
        s.alibabaVoice = s.alibabaVoice.trimmingCharacters(in: .whitespacesAndNewlines)
        s.elevenStyle = min(max(s.elevenStyle, 0), 1)
        s.azurePitch = min(max(s.azurePitch, -12), 12)
        s.azureVolume = min(max(s.azureVolume, -50), 50)
        s.azureStyle = s.azureStyle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        s.minimaxModel = s.minimaxModel.trimmingCharacters(in: .whitespacesAndNewlines)
        s.minimaxSpeed = min(max(s.minimaxSpeed, 0.5), 2.0)
        s.minimaxVol = min(max(s.minimaxVol, 0.1), 10)
        s.doubaoModel = s.doubaoModel.trimmingCharacters(in: .whitespacesAndNewlines)
        s.doubaoEmotion = s.doubaoEmotion.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !Self.doubaoEmotions.contains(s.doubaoEmotion) { s.doubaoEmotion = "" }
        s.doubaoEmotionScale = min(max(s.doubaoEmotionScale, 1), 5)
        s.mimoModel = s.mimoModel.trimmingCharacters(in: .whitespacesAndNewlines)
        s.deepgramSpeed = min(max(s.deepgramSpeed, 0.5), 1.5)
        s.deepgramExpressivity = min(max(s.deepgramExpressivity, -2), 2)
        s.xunfeiSpeed = min(max(s.xunfeiSpeed, 0), 100)
        s.xunfeiVolume = min(max(s.xunfeiVolume, 0), 100)
        s.xunfeiPitch = min(max(s.xunfeiPitch, 0), 100)
        s.manualModels = Self.cleanedModelIds(s.manualModels)
        s.hiddenModels = Self.cleanedModelIds(s.hiddenModels)
        return s
    }

    /// Trimmed, de-duplicated model ids, order kept, capped so a corrupt
    /// blob cannot grow the picker without bound.
    private static func cleanedModelIds(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in ids {
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !id.isEmpty, seen.insert(id).inserted { out.append(id) }
            if out.count >= 50 { break }
        }
        return out
    }

    /// Whitespace-free base64 that decodes within the size cap, or "" — a
    /// corrupt or oversized sample is dropped rather than sent.
    private static func normalizedCloneSample(_ raw: String) -> String {
        let compact = raw.filter { !$0.isWhitespace }
        guard !compact.isEmpty,
              let data = Data(base64Encoded: compact),
              data.count <= mimoCloneSampleMaxBytes else { return "" }
        return compact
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
/// across every vendor for the picker UI. `id` is what a custom model entry
/// carries (Fish voice id, FineVoice voice name-or-id, ElevenLabs voice_id,
/// Azure ShortName, MiniMax voice_id, or a static-table voice name).
struct VoiceCatalogItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    /// [batch24] The vendor's own name when `title` is a readable
    /// title derived from the subtitle fields (FineVoice slug / UUID
    /// names in a Chinese app); empty when title IS the vendor name.
    /// Shown small under the title and kept searchable — the derived
    /// title is never presented as an official name.
    var originalTitle: String = ""
    /// Empty when the vendor sent none.
    let description: String
    /// Empty when the vendor sent none.
    let language: String
    let sampleURL: URL?
}

/// One speech model in a vendor's model list, normalised for the model
/// picker. `id` is what synthesis sends (OpenAI/ElevenLabs/MiMo/Alibaba
/// model id).
struct VoiceModelItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    /// Empty when the vendor sent none.
    let description: String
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

/// [batch21-E, batch22-A] TLS-failure diagnosis for the FineVoice hosts
/// (aivoiceover/usage.fineshare.net site API, apis.finevoice.ai TTS API).
///
/// Root cause, verified against the live chains (2027-01-02):
/// *.fineshare.net serves only leaf → Sectigo Public Server
/// Authentication CA DV R36, whose issuer is the self-signed Sectigo
/// Public Server Authentication Root R46. The server sends no
/// cross-signed R46, and the iOS 15.4 trust store does not contain R46,
/// so chain building dead-ends and URLSession reports -1202 — on a
/// direct connection, with no proxy involved. apis.finevoice.ai serves
/// the same R36 intermediate but also the USERTrust-cross-signed R46
/// (and beyond), which old trust stores can anchor, so it validates.
/// `FineShareTrustDelegate` below therefore supplies the genuine R46
/// root as an additional trust anchor for *.fineshare.net and lets
/// Security.framework re-validate the whole presented chain (hostname,
/// dates, signatures) against system roots + R46. Validation is never
/// bypassed: a chain that does not build to a trusted root is rejected.
/// A TLS failure that still reaches this diagnosis means the presented
/// chain did not validate even with R46 supplied — a wrong device
/// clock, an intercepting proxy presenting its own certificate, or the
/// server changing its chain — not the missing-root problem, and not
/// an account problem. The message says so, keeping the original error
/// code(s) and device time so a screenshot is diagnosable.
enum FineVoiceTLSDiagnostic {

    /// FineVoice-owned domains this diagnosis applies to (any subdomain).
    private static let domains = ["fineshare.net", "finevoice.ai"]

    /// NSURLError codes that mean "the TLS handshake / certificate chain
    /// was rejected", as opposed to plain connectivity failures.
    private static let tlsCodes: Set<Int> = [
        URLError.secureConnectionFailed.rawValue,          // -1200
        URLError.serverCertificateHasBadDate.rawValue,     // -1201
        URLError.serverCertificateUntrusted.rawValue,      // -1202
        URLError.serverCertificateHasUnknownRoot.rawValue, // -1203
        URLError.serverCertificateNotYetValid.rawValue,    // -1204
    ]

    static func isFineVoiceHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The user-facing diagnosis for `error` against `host`, or nil when
    /// the error is not a TLS rejection or the host is not FineVoice's
    /// (callers then keep their generic transport message). `host` may
    /// be nil, in which case the failing URL inside the error is used.
    static func message(host: String?, error: Error) -> String? {
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain,
              tlsCodes.contains(nsError.code) else { return nil }
        let resolvedHost = host
            ?? (nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.host
            ?? (nsError.userInfo[NSURLErrorFailingURLStringErrorKey] as? String)
                .flatMap { URL(string: $0)?.host }
        guard let resolvedHost, isFineVoiceHost(resolvedHost) else { return nil }
        // Primary code plus any underlying (OSStatus) codes, verbatim.
        var codes = [String(nsError.code)]
        var underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        while let current = underlying {
            codes.append(String(current.code))
            underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm zzz"
        let detail = "\(resolvedHost) (error \(codes.joined(separator: "/")), device time \(formatter.string(from: Date())))"
        if FineShareTrustDelegate.isFineShareHost(resolvedHost) {
            return AppLocalized(
                "TLS certificate validation failed for \(detail). fineshare.net's certificate chain ends at the Sectigo Root R46, which older iOS versions do not trust, so Minis supplies that root and re-validates the full chain; this failure means the certificate actually presented still did not validate (for example a wrong device date & time, or a network proxy presenting a different certificate). Check that date & time are set automatically, then retry. Certificate validation is never bypassed.",
                comment: "FineVoice fineshare.net TLS failure after supplying the Sectigo R46 root, with host, error code and device time")
        }
        return AppLocalized(
            "TLS certificate validation failed for \(detail). This host's certificate chain is cross-signed for older iOS versions, so the certificate actually presented did not validate (for example a wrong device date & time, or a network proxy presenting a different certificate). Check that date & time are set automatically, then retry. Certificate validation is never bypassed.",
            comment: "FineVoice finevoice.ai TLS failure, with host, error code and device time")
    }
}

/// [batch22-A] Chain completion for *.fineshare.net (see
/// FineVoiceTLSDiagnostic for the root cause).
///
/// The bundled anchor is the self-signed Sectigo Public Server
/// Authentication Root R46 (DER, `SectigoPublicServerAuthenticationRootR46.cer`
/// in the app resources), downloaded 2027-01-02 from the CA Issuers AIA
/// of the R36 intermediate the server presents
/// (http://crt.sectigo.com/SectigoPublicServerAuthenticationRootR46.p7c)
/// and verified three ways: its SHA-256 fingerprint is
/// 7B:B6:47:A6:2A:EE:AC:88:BF:25:7A:A5:22:D0:1F:FE:A3:95:E0:AB:45:C7:3F:93:F6:56:54:EC:38:F2:5A:06,
/// its subject key identifier matches the R36 intermediate's authority
/// key identifier, and its public key is identical to the
/// USERTrust-cross-signed R46 that apis.finevoice.ai serves (the
/// cross-signed copy's fingerprint 92:F3:51:BF:…:C1:E6:C5 was present
/// both in that server's chain and in the AIA bundle).
/// `openssl verify` accepts the live *.fineshare.net leaf + R36
/// intermediate against this root.
///
/// Handling is deliberately narrow: only server-trust challenges for
/// fineshare.net / *.fineshare.net, only adding R46 to (not replacing)
/// the system anchors, then a full SecTrustEvaluateWithError on the
/// trust object URLSession built — which already carries the SSL
/// hostname policy for the challenged host. Success hands that trust
/// back as the credential; failure cancels the challenge. There is no
/// path that accepts a certificate without evaluation. If the bundled
/// root cannot be loaded (resource missing), the challenge falls back
/// to the system default handling, i.e. exactly the pre-batch22
/// behaviour, instead of failing closed on newer iOS versions whose
/// trust store already contains R46.
final class FineShareTrustDelegate: NSObject, URLSessionDelegate {
    static let shared = FineShareTrustDelegate()

    static func isFineShareHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        return host == "fineshare.net" || host.hasSuffix(".fineshare.net")
    }

    /// The bundled R46 root, loaded once. Nil only if the resource is
    /// missing or unreadable.
    private static let anchorCertificate: SecCertificate? = {
        guard let url = Bundle.main.url(
                forResource: "SectigoPublicServerAuthenticationRootR46",
                withExtension: "cer"),
              let data = try? Data(contentsOf: url) else { return nil }
        return SecCertificateCreateWithData(nil, data as CFData)
    }()

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition,
                                                  URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              Self.isFineShareHost(space.host),
              let trust = space.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        guard let anchor = Self.anchorCertificate else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // Supplement, never replace: system roots stay trusted (a future
        // fineshare.net renewal under another public CA must keep
        // working), R46 is added for the chain the server sends today.
        SecTrustSetAnchorCertificates(trust, [anchor] as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, false)
        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}

// MARK: - VoiceVendorCatalog
//
// Voice-library listing for every TTS vendor (live APIs for Fish Audio,
// FineVoice, ElevenLabs, Azure, MiniMax and Deepgram; static tables for
// OpenAI, MiMo, Alibaba Bailian, Doubao and iFlytek, which publish no voice
// list endpoint), speech-model listing where the vendor publishes one
// (OpenAI / ElevenLabs / MiMo / Alibaba GET .../models; Fish, MiniMax and
// Doubao have no speech-model list endpoint and use fixed official lists
// in VoiceVendorSettings), plus Fish credit, Deepgram project balances
// and voice cloning — the calls behind the provider detail UI. Pure
// logic + network:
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
        // [batch21-B] The documented API host is apis.finevoice.ai. A base
        // pointing at the website (finevoice.ai / www.finevoice.ai) — an
        // easy paste from the browser — answers the library request with
        // the site's HTML, which read as "cannot connect". Route the
        // website hosts to the API host; any other custom host is kept.
        if let host = URLComponents(string: base)?.host?.lowercased(),
           host == "finevoice.ai" || host == "www.finevoice.ai" {
            return "https://apis.finevoice.ai"
        }
        for suffix in ["/v1/voice/pagevoices", "/v1/voice", "/v1"] {
            if base.lowercased().hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
                while base.hasSuffix("/") { base.removeLast() }
                break
            }
        }
        return base.isEmpty ? "https://apis.finevoice.ai" : base
    }

    /// FineVoice's `language` filter takes locale codes (en-US, zh-CN,
    /// ja-JP — official API reference). A bare language code the user
    /// typed (en / zh) is expanded to the common locale instead of being
    /// sent as-is and matching nothing.
    static func fineVoiceLanguage(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("-"), !value.contains("_") else {
            return value.replacingOccurrences(of: "_", with: "-")
        }
        switch value.lowercased() {
        case "zh": return "zh-CN"
        case "en": return "en-US"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "es": return "es-ES"
        case "fr": return "fr-FR"
        case "de": return "de-DE"
        case "pt": return "pt-BR"
        case "ru": return "ru-RU"
        case "it": return "it-IT"
        case "ar": return "ar-SA"
        case "hi": return "hi-IN"
        default: return value
        }
    }

    // MARK: Language filtering / prioritisation [batch22-A]
    //
    // One scheme for every voice library that carries language data:
    // an explicit language code filters, otherwise app-language voices
    // are prioritised. Fish / FineVoice apply it on the server (their
    // APIs take a `language` parameter and paginate); the libraries
    // that return their whole list in one reply (Azure, ElevenLabs,
    // Deepgram and the static tables) apply the same rules locally
    // through these helpers. Vendors whose replies carry no language
    // at all (OpenAI's fixed voices, MiniMax's get_voice) keep no
    // language filter rather than filtering on empty data.

    /// The individual codes in a voice's language field, normalised:
    /// "zh-CN, en" / "zh/en" / "中文" → ["zh-cn", "en"] / ["zh", "en"].
    static func languageCodes(in languages: String) -> [String] {
        languages
            .split(whereSeparator: { $0 == "," || $0 == "/" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased()
                    .replacingOccurrences(of: "_", with: "-") }
            .map { $0 == "中文" ? "zh" : $0 }
            .filter { !$0.isEmpty }
    }

    /// Whether a voice speaking `languages` matches the filter `code`:
    /// equal, or one is the other's language prefix ("zh" matches
    /// "zh-CN" and a "zh-CN" filter matches a voice tagged only "zh").
    /// A multilingual voice ("multi") matches every code.
    static func languageMatches(_ languages: String, code: String) -> Bool {
        let wanted = code.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased().replacingOccurrences(of: "_", with: "-")
        guard !wanted.isEmpty else { return true }
        return languageCodes(in: languages).contains { candidate in
            candidate == wanted
                || candidate.hasPrefix(wanted + "-")
                || wanted.hasPrefix(candidate + "-")
                || candidate == "multi"
        }
    }

    /// App-language priority: 0 = the voice's first language is the
    /// app's, 1 = it also speaks the app's language, 2 = it does not
    /// list it. Stable-sorting by this rank is the local form of
    /// Fish's server-side app-language-first listing.
    static func languageRank(_ languages: String, appLanguage: String) -> Int {
        let codes = languageCodes(in: languages)
        let app = appLanguage.lowercased()
        func matches(_ candidate: String) -> Bool {
            candidate == app || candidate.hasPrefix(app + "-")
        }
        if let first = codes.first, matches(first) { return 0 }
        if codes.contains(where: matches) { return 1 }
        return 2
    }

    /// `items` stable-sorted with app-language voices first.
    static func appLanguageFirst(_ items: [VoiceCatalogItem],
                                 appLanguage: String) -> [VoiceCatalogItem] {
        items.enumerated().sorted { a, b in
            let rankA = languageRank(a.element.language, appLanguage: appLanguage)
            let rankB = languageRank(b.element.language, appLanguage: appLanguage)
            return rankA != rankB ? rankA < rankB : a.offset < b.offset
        }.map(\.element)
    }

    /// The ElevenLabs API base: the configured base with any trailing `/v1`
    /// removed (the endpoint below carries its own `/v1/...` path), matching
    /// how synthesis composes `{base}/v1/text-to-speech/...`.
    static func elevenLabsBase(fromBaseURL baseURL: String) -> String {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.lowercased().hasSuffix("/v1") {
            base = String(base.dropLast(3))
            while base.hasSuffix("/") { base.removeLast() }
        }
        return base.isEmpty ? "https://api.elevenlabs.io" : base
    }

    /// The Azure Speech base: the region host as configured
    /// (`https://eastasia.tts.speech.microsoft.com`), with a trailing
    /// `/cognitiveservices/v1` or `/cognitiveservices` removed.
    static func azureBase(fromBaseURL baseURL: String) -> String {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        for suffix in ["/cognitiveservices/v1", "/cognitiveservices"] {
            if base.lowercased().hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
                while base.hasSuffix("/") { base.removeLast() }
            }
        }
        return base
    }

    /// The MiniMax native-API base: the host root, with the chat-proxy
    /// `/anthropic` and any `/v1` segment stripped — the same derivation
    /// MiniMax synthesis uses for `/v1/t2a_v2`.
    static func minimaxBase(fromBaseURL baseURL: String) -> String {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        for suffix in ["/v1", "/anthropic"] {
            if base.lowercased().hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
                while base.hasSuffix("/") { base.removeLast() }
            }
        }
        return base.isEmpty ? "https://api.minimax.io" : base
    }

    // MARK: Fish Audio

    /// `GET {origin}/model?page_size=&page_number=&title=&self=` — the voice
    /// library, or only the account's own voices with `selfOnly`.
    static func fishVoices(key apiKey: String?, baseURL: String,
                           page: Int = 1, query title: String = "",
                           selfOnly: Bool = false,
                           language: String? = nil,
                           providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "Fish Audio")
        var query: [(String, String)] = [("page_size", "50"),
                                         ("page_number", "\(max(1, page))")]
        if !title.isEmpty { query.append(("title", title)) }
        if selfOnly { query.append(("self", "true")) }
        // [batch21-B] Official `language` filter (docs.fish.audio List
        // Models): the library defaults to the app language's voices.
        if let language, !language.isEmpty { query.append(("language", language)) }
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
                                                    detail: AppLocalized("no credit figure in the wallet response", comment: "Fish Audio credit parse failure"))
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

    /// `GET {base}/v1/voice/pagevoices` — one page of the voice library.
    /// Verified against the official API reference (api.finevoice.ai,
    /// List AI Voices) [batch21-B]: `page` is 0-based (the UI counts from
    /// 1, converted here — page=1 skipped the whole first page), the
    /// category parameter is spelled `categroy` upstream, `tts=true`
    /// keeps TTS-compatible voices, and `language` is a locale code.
    /// [batch23-B] `language` filters by the voice's language; there is
    /// no display-locale parameter, so `appLanguage` only steers which
    /// name/description fields the parser prefers when a row carries
    /// localised variants.
    static func fineVoices(key apiKey: String?, baseURL: String,
                           page: Int = 1,
                           language: String? = nil,
                           keyword: String? = nil,
                           appLanguage: String = "en",
                           providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "FineVoice")
        var query: [(String, String)] = [("page", "\(max(1, page) - 1)"),
                                         ("limit", "50"),
                                         ("categroy", "all"),
                                         ("tts", "true")]
        if let language, !language.isEmpty {
            query.append(("language", fineVoiceLanguage(language)))
        }
        if let keyword, !keyword.isEmpty { query.append(("keyword", keyword)) }
        let data = try await request(vendor: "FineVoice", providerId: providerId,
                                     url: url(fineVoiceBase(fromBaseURL: baseURL) + "/v1/voice/pagevoices",
                                              query: query),
                                     method: "GET", apiKey: key)
        return try parseFineVoiceVoices(data, appLanguage: appLanguage)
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

    // MARK: ElevenLabs

    /// `GET {base}/v1/voices` (`xi-api-key` header) — every voice on the
    /// account: premade, cloned and designed, with preview samples.
    static func elevenVoices(key apiKey: String?, baseURL: String,
                             providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "ElevenLabs")
        let data = try await request(vendor: "ElevenLabs", providerId: providerId,
                                     url: url(elevenLabsBase(fromBaseURL: baseURL) + "/v1/voices",
                                              query: []),
                                     method: "GET",
                                     headers: [("xi-api-key", key)])
        return try parseElevenVoices(data)
    }

    // MARK: Azure

    /// `GET {base}/cognitiveservices/voices/list`
    /// (`Ocp-Apim-Subscription-Key` header) — the region's full neural voice
    /// list (hundreds of rows; the UI searches it locally).
    static func azureVoices(key apiKey: String?, baseURL: String,
                            providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "Azure")
        let data = try await request(vendor: "Azure", providerId: providerId,
                                     url: url(azureBase(fromBaseURL: baseURL) + "/cognitiveservices/voices/list",
                                              query: []),
                                     method: "GET",
                                     headers: [("Ocp-Apim-Subscription-Key", key)])
        return try parseAzureVoices(data)
    }

    // MARK: MiniMax

    /// `POST {base}/v1/get_voice {"voice_type":"all"}` (Bearer) — system,
    /// cloned and generated voices in one reply.
    static func minimaxVoices(key apiKey: String?, baseURL: String,
                              providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "MiniMax")
        let data = try await request(vendor: "MiniMax", providerId: providerId,
                                     url: url(minimaxBase(fromBaseURL: baseURL) + "/v1/get_voice",
                                              query: []),
                                     method: "POST", apiKey: key,
                                     body: try JSONSerialization.data(
                                        withJSONObject: ["voice_type": "all"]),
                                     contentType: "application/json")
        return try parseMinimaxVoices(data)
    }

    /// The Deepgram API base: the configured host root, with a trailing
    /// `/v1` or `/v2` removed (endpoints below carry their own version).
    static func deepgramBase(fromBaseURL baseURL: String) -> String {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        for suffix in ["/v1", "/v2"] {
            if base.lowercased().hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
                while base.hasSuffix("/") { base.removeLast() }
            }
        }
        return base.isEmpty ? "https://api.deepgram.com" : base
    }

    /// `{base}/v1/models`, tolerating a base that already ends in `/v1`
    /// (OpenAI, MiMo and OpenAI-shaped relays).
    static func modelsURLString(fromBaseURL baseURL: String, fallback: String) -> String {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.isEmpty { base = fallback }
        return base.lowercased().hasSuffix("/v1") ? base + "/models" : base + "/v1/models"
    }

    /// The Alibaba Bailian origin (scheme + host + port) of a compatible-
    /// mode base, for the native `/api/v1/...` endpoints.
    static func alibabaOrigin(fromBaseURL baseURL: String) -> String {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parts = URLComponents(string: base), let scheme = parts.scheme,
           let host = parts.host, !host.isEmpty {
            return "\(scheme)://\(host)" + (parts.port.map { ":\($0)" } ?? "")
        }
        return "https://dashscope.aliyuncs.com"
    }

    // MARK: Speech model listing
    //
    // Vendors with an official model-list endpoint, verified 2027-01-01:
    // OpenAI GET /v1/models, ElevenLabs GET /v1/models, MiMo
    // GET /v1/models, Alibaba GET /api/v1/models (native catalog; the
    // compatible-mode list omits some audio models). Fish (GET /model is
    // voices), MiniMax and Doubao publish none — fixed lists + manual
    // entry cover them. Azure / iFlytek / FineVoice have no model choice:
    // the voice is the selection.

    /// OpenAI (and OpenAI-shaped relays): `GET {base}/v1/models` (Bearer),
    /// filtered to speech models. A relay whose ids carry no "tts" marker
    /// gets its full list back rather than an empty picker.
    static func openAIModels(key apiKey: String?, baseURL: String,
                             providerId: String? = nil) async throws -> [VoiceModelItem] {
        let key = try requireKey(apiKey, vendor: "OpenAI")
        let data = try await request(
            vendor: "OpenAI", providerId: providerId,
            url: url(modelsURLString(fromBaseURL: baseURL,
                                     fallback: "https://api.openai.com"), query: []),
            method: "GET", apiKey: key)
        return try parseOpenAIModels(data)
    }

    /// ElevenLabs: `GET {base}/v1/models` (`xi-api-key`), filtered to
    /// `can_do_text_to_speech`.
    static func elevenModels(key apiKey: String?, baseURL: String,
                             providerId: String? = nil) async throws -> [VoiceModelItem] {
        let key = try requireKey(apiKey, vendor: "ElevenLabs")
        let data = try await request(
            vendor: "ElevenLabs", providerId: providerId,
            url: url(elevenLabsBase(fromBaseURL: baseURL) + "/v1/models", query: []),
            method: "GET", headers: [("xi-api-key", key)])
        return try parseElevenModels(data)
    }

    /// MiMo: `GET {base}/v1/models` (`api-key` header, Bearer also sent),
    /// filtered to the TTS models.
    static func mimoModels(key apiKey: String?, baseURL: String,
                           providerId: String? = nil) async throws -> [VoiceModelItem] {
        let key = try requireKey(apiKey, vendor: "MiMo")
        let data = try await request(
            vendor: "MiMo", providerId: providerId,
            url: url(modelsURLString(fromBaseURL: baseURL,
                                     fallback: "https://api.xiaomimimo.com"), query: []),
            method: "GET", apiKey: key, headers: [("api-key", key)])
        return try parseMimoModels(data)
    }

    /// Alibaba Bailian: `GET {origin}/api/v1/models` (Bearer), paged,
    /// filtered to CosyVoice / Qwen-TTS speech models.
    static func alibabaModels(key apiKey: String?, baseURL: String,
                              providerId: String? = nil) async throws -> [VoiceModelItem] {
        let key = try requireKey(apiKey, vendor: "Alibaba Bailian")
        let origin = alibabaOrigin(fromBaseURL: baseURL)
        var items: [VoiceModelItem] = []
        var seen = Set<String>()
        // The native catalog runs to hundreds of models; page through it
        // (bounded) and keep only the speech ones.
        for page in 1...10 {
            let data = try await request(
                vendor: "Alibaba Bailian", providerId: providerId,
                url: url(origin + "/api/v1/models",
                         query: [("page_no", "\(page)"), ("page_size", "100")]),
                method: "GET", apiKey: key)
            let batch = try parseAlibabaModels(data)
            let fresh = batch.items.filter { seen.insert($0.id).inserted }
            items.append(contentsOf: fresh)
            if !batch.hasMore || fresh.isEmpty { break }
        }
        return items
    }

    // MARK: Deepgram

    /// `GET {base}/v1/models` (`Authorization: Token`) — the TTS half of
    /// the catalog: every Aura / Aura-2 / Flux voice-model. Deepgram has
    /// no separate voice list; the model string IS the voice, so rows
    /// install as voice-output entries and preview by synthesis.
    static func deepgramVoices(key apiKey: String?, baseURL: String,
                               providerId: String? = nil) async throws -> [VoiceCatalogItem] {
        let key = try requireKey(apiKey, vendor: "Deepgram")
        let data = try await request(
            vendor: "Deepgram", providerId: providerId,
            url: url(deepgramBase(fromBaseURL: baseURL) + "/v1/models", query: []),
            method: "GET", headers: [("Authorization", "Token \(key)")])
        return try parseDeepgramVoices(data)
    }

    /// Project credit balances: `GET {base}/v1/projects`, then
    /// `GET {base}/v1/projects/{id}/balances` per project (Token auth).
    /// Summed per currency unit; a key without billing access fails with
    /// the vendor's own message instead of a fabricated figure.
    static func deepgramBalance(key apiKey: String?, baseURL: String,
                                providerId: String? = nil) async throws -> String {
        let key = try requireKey(apiKey, vendor: "Deepgram")
        let base = deepgramBase(fromBaseURL: baseURL)
        let headers = [("Authorization", "Token \(key)")]
        let projectsData = try await request(
            vendor: "Deepgram", providerId: providerId,
            url: url(base + "/v1/projects", query: []),
            method: "GET", headers: headers)
        let projectIds = parseDeepgramProjectIds(projectsData)
        guard !projectIds.isEmpty else {
            throw VoiceCatalogError.invalidResponse(
                vendor: "Deepgram", detail: AppLocalized("no project in the projects response", comment: "Deepgram balance parse failure"))
        }
        var totals: [(units: String, amount: Double)] = []
        var firstError: VoiceCatalogError?
        for projectId in projectIds.prefix(10) {
            do {
                let data = try await request(
                    vendor: "Deepgram", providerId: providerId,
                    url: url(base + "/v1/projects/" + pathEscaped(projectId) + "/balances",
                             query: []),
                    method: "GET", headers: headers)
                for balance in parseDeepgramBalances(data) {
                    if let index = totals.firstIndex(where: { $0.units == balance.units }) {
                        totals[index].amount += balance.amount
                    } else {
                        totals.append(balance)
                    }
                }
            } catch let e as VoiceCatalogError {
                if firstError == nil { firstError = e }
            }
        }
        guard !totals.isEmpty else {
            if let firstError { throw firstError }
            throw VoiceCatalogError.invalidResponse(
                vendor: "Deepgram", detail: AppLocalized("no balance in the balances response", comment: "Deepgram balance parse failure"))
        }
        return totals.map { "\(formatNumber($0.amount)) \($0.units)" }
            .joined(separator: " · ")
    }

    // MARK: Static voice tables
    //
    // Vendors with no list endpoint. Ids are the voice names synthesis takes;
    // titles/descriptions mirror the seeded model entries where they exist.

    /// OpenAI's 13 built-in voices (gpt-4o-mini-tts / tts-1).
    static let openAIVoices: [VoiceCatalogItem] = [
        "alloy", "echo", "fable", "onyx", "nova", "shimmer", "coral",
        "verse", "ballad", "ash", "sage", "marin", "cedar",
    ].map { name in
        VoiceCatalogItem(id: name, title: name.capitalized,
                         description: "", language: "", sampleURL: nil)
    }

    /// MiMo preset voices, as seeded in the provider template.
    static let mimoVoices: [VoiceCatalogItem] = [
        ("mimo_default", "MiMo 默认 (Auto)", ""),
        ("冰糖", "冰糖 (中文, 女)", "中文"),
        ("茉莉", "茉莉 (中文, 女)", "中文"),
        ("苏打", "苏打 (中文, 男)", "中文"),
        ("白桦", "白桦 (中文, 男)", "中文"),
        ("Mia", "Mia (EN, F)", "en"),
        ("Chloe", "Chloe (EN, F)", "en"),
        ("Milo", "Milo (EN, M)", "en"),
        ("Dean", "Dean (EN, M)", "en"),
    ].map { id, title, language in
        VoiceCatalogItem(id: id, title: title, description: "",
                         language: language, sampleURL: nil)
    }

    /// Alibaba Bailian CosyVoice-v2 system voices (the seeded model's
    /// library; the common picks — the full list runs to 70+).
    static let alibabaVoices: [VoiceCatalogItem] = [
        ("longxiaochun_v2", "龙小淳", "知性积极女"),
        ("longxiaoxia_v2", "龙小夏", "沉稳权威女"),
        ("longyumi_v2", "YUMI", "正经青年女"),
        ("longwan_v2", "龙婉", "积极知性女"),
        ("longcheng_v2", "龙橙", "智慧青年男"),
        ("longhua_v2", "龙华", "元气甜美女"),
        ("longshu_v2", "龙书", "沉稳青年男"),
        ("longjing_v2", "龙婧", "典型播音女"),
        ("longshuo_v2", "龙硕", "博才干练男"),
        ("longxiaobai_v2", "龙小白", "沉稳播报女"),
        ("loongbella_v2", "Bella2.0", "精准干练女"),
        ("longfeifei_v2", "龙菲菲", "甜美娇气女"),
        ("longze_v2", "龙泽", "温暖元气男"),
        ("longhao_v2", "龙浩", "多情忧郁男"),
        ("longqiang_v2", "龙嫱", "浪漫风情女"),
        ("longyan_v2", "龙颜", "温暖春风女"),
        ("longxiaocheng_v2", "龙小诚", "磁性低音男"),
        ("longzhe_v2", "龙哲", "呆板大暖男"),
        ("longtian_v2", "龙天", "磁性理智男"),
        ("longxing_v2", "龙星", "温婉邻家女"),
        ("longyue_v2", "龙悦", "温暖磁性女"),
        ("longmiao_v2", "龙妙", "抑扬顿挫女"),
        ("longxiu_v2", "龙修", "博才说书男"),
        ("longyuan_v2", "龙媛", "温暖治愈女"),
        ("longanli", "龙安莉", "利落从容女"),
        ("longanlang", "龙安朗", "清爽利落男"),
        ("longanyun", "龙安昀", "居家暖男"),
        ("longanrou", "龙安柔", "温柔闺蜜女"),
        ("longhuhu", "龙呼呼", "天真烂漫女童"),
        ("longjielidou_v2", "龙杰力豆", "阳光顽皮男"),
        // CosyVoice-v3 voices (read with their own model version)
        ("longxiaochun_v3", "龙小淳 V3", "知性积极女 · cosyvoice-v3-flash"),
        ("longwan_v3", "龙婉 V3", "细腻柔声女 · cosyvoice-v3-flash"),
        ("longanhuan", "龙安欢", "欢脱元气女 · cosyvoice-v3-plus"),
        ("longanyang", "龙安洋", "阳光大男孩 · cosyvoice-v3-plus"),
    ].map { id, title, description in
        VoiceCatalogItem(id: id, title: title, description: description,
                         language: "zh/en", sampleURL: nil)
    }

    /// Doubao official voices: the seeded picks plus the common Seed TTS 2.0
    /// (uranus) and 1.0 (moon) voices.
    static let doubaoVoices: [VoiceCatalogItem] = [
        // Seed TTS 2.0 (uranus)
        ("zh_female_xiaohe_uranus_bigtts", "小何 (通用, 女)"),
        ("zh_female_vv_uranus_bigtts", "Vivi (表现力, 女)"),
        ("zh_female_cancan_uranus_bigtts", "灿灿 (通用, 女)"),
        ("zh_male_liufei_uranus_bigtts", "刘飞 (通用, 男)"),
        ("zh_male_m191_uranus_bigtts", "云舟 (清爽, 男)"),
        ("zh_male_taocheng_uranus_bigtts", "小天 (通用, 男)"),
        ("zh_female_qingxinnvsheng_uranus_bigtts", "清新女声"),
        ("zh_female_tianmeixiaoyuan_uranus_bigtts", "甜美小源"),
        ("zh_female_shuangkuaisisi_uranus_bigtts", "爽快思思 (爽朗, 女)"),
        ("zh_female_linjianvhai_uranus_bigtts", "邻家女孩"),
        ("zh_male_shaonianzixin_uranus_bigtts", "少年梓辛"),
        ("zh_female_meilinvyou_uranus_bigtts", "魅力女友"),
        ("zh_female_liuchangnv_uranus_bigtts", "流畅女声"),
        ("zh_male_ruyayichen_uranus_bigtts", "儒雅逸辰"),
        ("zh_female_sajiaoxuemei_uranus_bigtts", "撒娇学妹"),
        ("zh_female_kefunvsheng_uranus_bigtts", "暖阳女声 (客服)"),
        ("zh_female_xiaoxue_uranus_bigtts", "儿童绘本"),
        ("zh_female_yingyujiaoxue_uranus_bigtts", "Tina老师"),
        ("en_male_tim_uranus_bigtts", "Tim (EN, M)"),
        ("en_female_dacey_uranus_bigtts", "Dacey (EN, F)"),
        ("en_female_stokie_uranus_bigtts", "Stokie (EN, F)"),
        // Seed TTS 1.0 (moon)
        ("zh_female_shuangkuaisisi_moon_bigtts", "爽快思思 (爽朗, 女)"),
        ("zh_female_sajiaonvyou_moon_bigtts", "撒娇女友 (撒娇, 女)"),
        ("zh_female_gaolengyujie_moon_bigtts", "高冷御姐 (御姐, 女)"),
        ("multi_female_shuangkuaisisi_moon_bigtts", "爽快思思 (多语, 女)"),
        ("zh_male_wennuanahu_moon_bigtts", "温暖阿虎"),
        ("zh_male_yuanboxiaoshu_moon_bigtts", "渊博小叔"),
        ("zh_male_yangguangqingnian_moon_bigtts", "阳光青年"),
        ("zh_female_tianmeiyueyue_moon_bigtts", "甜美悦悦"),
        ("zh_female_qingchezizi_moon_bigtts", "清澈梓梓"),
        ("zh_female_kailangjiejie_moon_bigtts", "开朗姐姐"),
        ("zh_female_qinqienvsheng_moon_bigtts", "亲切女声"),
        ("zh_female_wanwanxiaohe_moon_bigtts", "湾湾小何 (台湾腔)"),
        ("zh_female_daimengchuanmei_moon_bigtts", "呆萌川妹 (四川腔)"),
    ].map { id, title in
        VoiceCatalogItem(id: id, title: title, description: "",
                         language: id.hasPrefix("en_") ? "en" : "zh",
                         sampleURL: nil)
    }

    /// iFlytek online-TTS speakers (vcn). iFlytek publishes no list
    /// endpoint; a speaker must also be enabled for the app in the
    /// console or synthesis answers 11200 — previewing a row is the
    /// availability test. Manual entry covers the rest of the catalog.
    static let xunfeiVoices: [VoiceCatalogItem] = [
        ("xiaoyan", "小燕 (中文, 女)", "zh"),
        ("aisjiuxu", "许久 (中文, 男)", "zh"),
        ("xiaoyu", "小宇 (中文, 男)", "zh"),
        ("xiaoqi", "小琪 (中文, 女)", "zh"),
        ("xiaofeng", "小峰 (中文, 男)", "zh"),
        ("xiaomei", "小梅 (中文, 女)", "zh"),
        ("aisxping", "小萍 (中文, 女)", "zh"),
        ("aisjinger", "小婧 (中文, 女)", "zh"),
        ("xiaolin", "小琳 (中文, 女)", "zh"),
        ("xiaorong", "小蓉 (中文, 女)", "zh"),
        ("xiaoying", "小莹 (中文, 女)", "zh"),
        ("xiaoxin", "小新 (中文, 男)", "zh"),
        ("x3_xiaoyue", "小月 (粤语, 女)", "zh-HK"),
        ("Catherine", "Catherine (EN, F)", "en"),
        ("x_John", "John (EN, M)", "en"),
    ].map { id, title, language in
        VoiceCatalogItem(id: id, title: title, description: "",
                         language: language, sampleURL: nil)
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

    /// One authenticated request on the instance's network route: Bearer by
    /// default (`apiKey`), or the vendor's own auth header via `headers`
    /// (ElevenLabs `xi-api-key`, Azure `Ocp-Apim-Subscription-Key`).
    /// Non-2xx, and a 2xx body carrying an `error` envelope, both throw with
    /// the vendor's own message when it sent one.
    private static func request(vendor: String, providerId: String?, url: URL?,
                                method: String, apiKey: String? = nil,
                                headers: [(String, String)] = [],
                                body: Data? = nil, contentType: String? = nil) async throws -> Data {
        guard let url else {
            throw VoiceCatalogError.invalidResponse(vendor: vendor, detail: AppLocalized("invalid base URL", comment: "Voice catalog: bad configured base URL"))
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method
        if let apiKey {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        for (field, value) in headers {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let contentType { urlRequest.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        urlRequest.httpBody = body
        let tag = providerId.map { NetworkSessionFactory.tag(forProvider: $0) }
            ?? NetworkSessionFactory.ambientTag
        // [batch22-A] The delegate only acts on *.fineshare.net
        // server-trust challenges (a custom FineVoice base could point
        // there); every other host keeps the system default handling.
        let session = NetworkSessionFactory.session(
            "voice-catalog", tag: tag, delegate: FineShareTrustDelegate.shared, make: {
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
            // [batch21-E] apis.finevoice.ai TLS rejections get the same
            // actionable diagnosis as the fineshare.net site hosts.
            throw VoiceCatalogError.transport(
                vendor: vendor,
                message: FineVoiceTLSDiagnostic.message(host: url.host, error: error)
                    ?? error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw VoiceCatalogError.invalidResponse(vendor: vendor, detail: AppLocalized("non-HTTP response", comment: "Voice catalog: non-HTTP reply"))
        }
        guard (200..<300).contains(http.statusCode) else {
            // [batch21-F] A non-JSON error body (plain text / HTML page)
            // still carries the reason; show a snippet of it instead of
            // a bare status with no cause.
            throw VoiceCatalogError.http(vendor: vendor, status: http.statusCode,
                                         message: errorMessage(in: data) ?? bodySnippet(data))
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
    /// `{"msg":...}` (possibly nested under `data`), plus the alternate
    /// spellings seen in the wild (`errorCode`/`errorMessage`,
    /// `description`/`reason`, an `errors` array, FastAPI's `detail`
    /// array). [batch21-F] FineVoice validation failures arrive as
    /// HTTP 200 with an `error` object (official quickstart), and its
    /// message field is not always spelled `message` — missing a
    /// spelling used to surface as a bare "unknown error".
    static func errorMessage(in data: Data) -> String? {
        guard let obj = jsonValue(data) as? [String: Any] else { return nil }
        return errorMessage(inObject: obj)
    }

    private static let errorMessageKeys = ["message", "msg", "detail",
                                           "errorMessage", "error_message",
                                           "description", "reason", "title"]
    private static let errorCodeKeys = ["code", "type", "errorCode",
                                        "error_code", "status", "statusCode",
                                        "status_code"]

    static func errorMessage(inObject obj: [String: Any]) -> String? {
        if let error = obj["error"] as? [String: Any] {
            if let text = codeMessageText(in: error) { return text }
            // One more nesting level: {"error": {"error": {...}}}.
            if let nested = errorMessage(inObject: error) { return nested }
        }
        if let error = obj["error"] as? String,
           !error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return error
        }
        if let errors = obj["errors"] as? [Any] {
            let parts = errors.compactMap { entry -> String? in
                if let text = entry as? String, !text.isEmpty { return text }
                if let dict = entry as? [String: Any] {
                    return codeMessageText(in: dict)
                        ?? firstString(dict, errorMessageKeys)
                }
                return nil
            }
            if !parts.isEmpty { return parts.joined(separator: "; ") }
        }
        // ElevenLabs: {"detail": {"status": "...", "message": "..."}}.
        if let detail = obj["detail"] as? [String: Any],
           let text = codeMessageText(in: detail) {
            return text
        }
        // FastAPI: {"detail": [{"msg": "...", ...}]}.
        if let detail = obj["detail"] as? [Any] {
            let parts = detail.compactMap { entry -> String? in
                (entry as? [String: Any]).flatMap { firstString($0, errorMessageKeys) }
            }
            if !parts.isEmpty { return parts.joined(separator: "; ") }
        }
        // MiniMax: {"base_resp": {"status_code": n, "status_msg": "..."}}.
        if let base = obj["base_resp"] as? [String: Any],
           let message = firstString(base, ["status_msg"] + errorMessageKeys) {
            return message
        }
        if let text = codeMessageText(in: obj) { return text }
        if let data = obj["data"] as? [String: Any] { return errorMessage(inObject: data) }
        return nil
    }

    /// "code: message" / "message" / "code" from one object, nil when it
    /// carries neither.
    private static func codeMessageText(in obj: [String: Any]) -> String? {
        let message = firstString(obj, errorMessageKeys)
        let code = firstString(obj, errorCodeKeys)
        switch (code, message) {
        case let (code?, message?): return "\(code): \(message)"
        case let (nil, message?): return message
        case let (code?, nil): return code
        case (nil, nil): return nil
        }
    }

    /// A 2xx body that still carries an `error` object is a failure wearing a
    /// success status; a bare `message` on a 2xx is not (listings carry one).
    ///
    /// [batch21-B/F] FineShare-style envelopes carry `error` on SUCCESS
    /// too. Every success shape is recognised, not just a success code:
    /// `error` null / false / 0 / "" / {} / [], a success code
    /// ("0000" / "0001" / 0 / 200 / "success" / "ok", numeric or
    /// string), a success message with no code, and a top-level
    /// `success: true`. [batch22-A] The official FineVoice library's
    /// success reply is `{"error":{"code":null,"message":null},
    /// "data":{...}}`: an error object whose code AND message are both
    /// unreadable (null / empty / missing, and nothing else readable in
    /// it) is no error at all. Anything else is a failure and MUST name
    /// its cause: the vendor's message when it sent one, otherwise the
    /// error object's own field names — never "unknown error".
    static func errorEnvelopeMessage(in data: Data) -> String? {
        guard let obj = jsonValue(data) as? [String: Any],
              let rawError = obj["error"], !(rawError is NSNull) else { return nil }
        if let flag = obj["success"] as? NSNumber, isBool(flag), flag.boolValue {
            return nil
        }
        let successCodes: Set<String> = ["0000", "0001", "0", "200",
                                         "success", "ok", "true"]
        let successMessages: Set<String> = ["success", "ok", "successful",
                                            "成功", "操作成功"]
        switch rawError {
        case let flag as NSNumber where isBool(flag):
            if !flag.boolValue { return nil }
        case let number as NSNumber:
            if successCodes.contains(number.stringValue.lowercased()) { return nil }
        case let text as String:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || successMessages.contains(trimmed.lowercased()) {
                return nil
            }
            return trimmed
        case let list as [Any]:
            if list.isEmpty { return nil }
        case let error as [String: Any]:
            if error.isEmpty { return nil }
            let code = firstString(error, errorCodeKeys)
            if let code, successCodes.contains(code.lowercased()) {
                return nil
            }
            let message = firstString(error, errorMessageKeys)
            if code == nil, let message,
               successMessages.contains(message.lowercased()) {
                return nil
            }
            // [batch22-A] {"code":null,"message":null} (either field
            // null / empty / missing) is the official library's SUCCESS
            // envelope, not a failure. Only when nothing else readable
            // rides along: a nested error object with a real message,
            // or an unknown field carrying a value ({"weird":1}), still
            // counts as a failure below and names its cause.
            if code == nil, message == nil {
                if let nested = error["error"] as? [String: Any],
                   let text = errorMessage(inObject: ["error": nested]) {
                    return text
                }
                if error.values.allSatisfy({ Self.isUnreadableErrorValue($0) }) {
                    return nil
                }
            }
            if let text = errorMessage(inObject: obj) { return text }
            let fields = error.keys.sorted().joined(separator: ", ")
            return AppLocalized(
                "the service reported an error without a message (error fields: \(fields))",
                comment: "Voice catalog: error envelope with no readable message; the interpolated value lists its field names")
        default:
            break
        }
        if let text = errorMessage(inObject: obj) { return text }
        return AppLocalized(
            "the service reported an error without a message",
            comment: "Voice catalog: error envelope with no readable message")
    }

    /// A short plain-text excerpt of a non-JSON body, for error display.
    private static func bodySnippet(_ data: Data) -> String? {
        guard let raw = String(data: data, encoding: .utf8) else { return nil }
        let flat = raw.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !flat.isEmpty, !flat.hasPrefix("<") else { return nil }
        return String(flat.prefix(200))
    }

    /// A JSON value that carries no readable error information: null,
    /// an empty/blank string, false, or an empty array/object.
    /// [batch22-A]
    private static func isUnreadableErrorValue(_ value: Any) -> Bool {
        switch value {
        case is NSNull:
            return true
        case let text as String:
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case let flag as NSNumber where isBool(flag):
            return !flag.boolValue
        case let list as [Any]:
            return list.isEmpty
        case let dict as [String: Any]:
            return dict.isEmpty
                || dict.values.allSatisfy { isUnreadableErrorValue($0) }
        default:
            return false
        }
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
        let keys = ["items", "list", "records", "results", "voices", "models",
                    "content", "rows", "data"]
        guard let value = jsonValue(data) else { return nil }
        if let rows = asRows(value) { return rows }
        guard let obj = value as? [String: Any] else { return nil }
        for key in keys {
            if let rows = asRows(obj[key]) { return rows }
        }
        // One more envelope level (data.page.list and friends), still only
        // through named containers so a samples/tags array is never taken
        // for the voice list.
        for containerKey in ["data", "page", "result"] {
            if let inner = obj[containerKey] as? [String: Any] {
                for key in keys {
                    if let rows = asRows(inner[key]) { return rows }
                }
                if let page = inner["page"] as? [String: Any] {
                    for key in keys {
                        if let rows = asRows(page[key]) { return rows }
                    }
                }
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
                                       "audio_url", "demoUrl", "demo_url", "auditionUrl",
                                       "mp3url", "mp3Url", "sample", "preview", "audio"]),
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
            // Keep every language (Fish voices are often multilingual):
            // the library's app-language prioritisation matches against
            // the whole list, not just the first entry. [batch21-B]
            var codes: [String] = []
            for entry in languages {
                if let value = entry as? String, !value.isEmpty { codes.append(value) }
                if let dict = entry as? [String: Any],
                   let value = firstString(dict, ["code", "language", "name"]) {
                    codes.append(value)
                }
            }
            if !codes.isEmpty { return codes.joined(separator: ", ") }
        }
        return nil
    }

    // MARK: Response parsers

    private static func parseFishVoices(_ data: Data) throws -> [VoiceCatalogItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "Fish Audio",
                                                    detail: AppLocalized("no voice list in the response", comment: "Voice catalog parse failure"))
        }
        var seen = Set<String>()
        return rows.compactMap { row in
            guard let id = firstString(row, ["_id", "id", "modelId", "model_id"]),
                  seen.insert(id).inserted else { return nil }
            return VoiceCatalogItem(
                id: id,
                title: firstString(row, ["title", "name"]) ?? id,
                description: firstString(row, ["description", "desc"]) ?? "",
                language: language(in: row) ?? "",
                sampleURL: sampleURL(in: row))
        }
    }

    /// [batch23-B] FineVoice names are English / English+digits slugs and
    /// the documented API offers no display-language parameter (`language`
    /// on pagevoices is a voice-language FILTER; the response schema is
    /// undocumented — verified against api.finevoice.ai List AI Voices,
    /// 2027-01-02). So no Chinese name is invented here. What the row
    /// does carry is surfaced instead: a localised name/description field
    /// when the reply happens to include one (preferred in the app
    /// language, and a Chinese description is preferred over an English
    /// one for a Chinese app), then description, category, gender, age,
    /// style and tags as the subtitle — the same fields the finevoice.ai
    /// library cards show under each name. Search covers all of it
    /// through `description`.
    /// Internal (not private) for the standalone tests.
    static func parseFineVoiceVoices(_ data: Data,
                                     appLanguage: String = "en") throws -> [VoiceCatalogItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "FineVoice",
                                                    detail: AppLocalized("no voice list in the response", comment: "Voice catalog parse failure"))
        }
        var seen = Set<String>()
        return rows.compactMap { row in
            // The TTS `voice` value is the voice's name/slug (the imported
            // packs' `vid`); prefer it over a numeric row id when both are
            // present, or synthesis would send the row id as the voice.
            guard let id = firstString(row, ["vid", "voiceId", "voice_id", "modelName",
                                             "model_name", "slug", "name", "title",
                                             "id", "uuid"]),
                  seen.insert(id).inserted else { return nil }
            let plainName = firstString(row, ["title", "name", "voiceName", "voice_name",
                                              "displayName", "display_name", "nickName"])
            // [batch24] Alias-shaped fields, when the row carries one:
            // preferred over the slug only when it actually reads in
            // the app language (a Chinese alias for a Chinese app).
            let alias = firstString(row, ["alias", "aliases", "nick_name",
                                          "nickname", "voiceAlias", "voice_alias"])
            let localizedName = fineVoiceLocalizedField(
                row, bases: ["name", "title", "voiceName", "displayName"],
                appLanguage: appLanguage)
            let vendorTitle = localizedName
                ?? (appLanguage.lowercased() == "zh" && alias.map(containsCJK) == true
                    ? alias : nil)
                ?? plainName ?? id
            var parts: [String] = []
            func add(_ value: String?) {
                guard let value, !value.isEmpty,
                      value != vendorTitle, value != id,
                      !parts.contains(value) else { return }
                parts.append(value)
            }
            // Description first (the readable line), Chinese preferred
            // for a Chinese app when both are present.
            let descriptionText = fineVoiceDescription(row, appLanguage: appLanguage)
            add(descriptionText)
            // The plain (English) name stays searchable/visible when a
            // localised title replaced it.
            if vendorTitle != plainName { add(plainName) }
            for keys in [["primary_category", "primaryCategory", "category",
                          "categroy", "sub_category", "subCategory"],
                         ["gender"], ["age"], ["style"], ["accent"]] {
                if let value = firstString(row, keys) {
                    add(fineVoiceTagLabel(value))
                }
            }
            for tag in fineVoiceTags(row) {
                add(fineVoiceTagLabel(tag))
            }
            // [batch24] Chinese title display: the documented
            // pagevoices rows carry no Chinese name field (checked
            // again — name/title/voiceName/displayName + localised
            // variants + alias fields above), so a slug ("senior-lily",
            // "iron-judge") or UUID title in a Chinese app gets a
            // short readable title distilled from its own subtitle
            // fields (style + age + gender, else the first Chinese
            // description clause). It is a description, not an
            // invented official name: the vendor name stays visible
            // small (`originalTitle`, plus the id line) and searchable.
            var title = vendorTitle
            var originalTitle = ""
            if appLanguage.lowercased() == "zh", !containsCJK(vendorTitle),
               let derived = fineVoiceDerivedChineseTitle(
                   row: row, description: descriptionText) {
                title = derived
                originalTitle = vendorTitle
            }
            return VoiceCatalogItem(
                id: id,
                title: title,
                originalTitle: originalTitle,
                description: parts.joined(separator: " · "),
                language: language(in: row) ?? "",
                sampleURL: sampleURL(in: row))
        }
    }

    /// A field localised for `appLanguage`, when the row carries one:
    /// `name_zh` / `nameZh` / `zh_name` (and `chineseName` for zh),
    /// likewise for the other bases. Nil when absent — the caller falls
    /// back to the plain field, never to an invented translation.
    private static func fineVoiceLocalizedField(_ row: [String: Any],
                                                bases: [String],
                                                appLanguage: String) -> String? {
        let lang = appLanguage.lowercased()
        guard lang.count == 2 else { return nil }
        var keys: [String] = []
        for base in bases {
            keys += ["\(base)_\(lang)", "\(base)\(lang.capitalized)",
                     "\(lang)_\(base)", "\(base)-\(lang)"]
        }
        if lang == "zh" {
            // Name-shaped extras only for name bases, description-shaped
            // only for description bases — never cross the two.
            if bases.contains("name") {
                keys += ["chineseName", "cnName", "name_cn", "nameCn"]
            }
            if bases.contains("description") {
                keys += ["chineseDescription", "cnDescription"]
            }
        }
        return firstString(row, keys)
    }

    /// The row's description, preferring a localised one, then — for a
    /// Chinese app — any description field that actually contains
    /// Chinese over an English one, then the first present.
    private static func fineVoiceDescription(_ row: [String: Any],
                                             appLanguage: String) -> String? {
        if let localized = fineVoiceLocalizedField(
            row, bases: ["description", "desc", "intro"],
            appLanguage: appLanguage) {
            return localized
        }
        let candidates = ["description", "desc", "intro", "remark"]
            .compactMap { firstString(row, [$0]) }
        if appLanguage.lowercased() == "zh",
           let chinese = candidates.first(where: containsCJK) {
            return chinese
        }
        return candidates.first
    }

    private static func containsCJK(_ value: String) -> Bool {
        value.unicodeScalars.contains {
            (0x4E00...0x9FFF).contains($0.value)
                || (0x3400...0x4DBF).contains($0.value)
        }
    }

    /// `tags` / `labels` as a list of strings (or `{name|value|label}`
    /// objects), or one comma-separated string.
    private static func fineVoiceTags(_ row: [String: Any]) -> [String] {
        for key in ["tags", "labels", "tag"] {
            if let list = row[key] as? [Any] {
                let values = list.compactMap { entry -> String? in
                    if let value = entry as? String { return value }
                    if let dict = entry as? [String: Any] {
                        return firstString(dict, ["name", "value", "label", "title"])
                    }
                    return nil
                }.map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if !values.isEmpty { return values }
            }
            if let value = firstString(row, [key]) {
                return value.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
        }
        return []
    }

    /// A category / gender / age / style value as a readable label:
    /// known FineVoice enum slugs (the documented `primary_category`
    /// values, gender, the website's age bands) localise through the
    /// app's own strings — these are UI labels, not voice names — and
    /// anything else is prettified (`voice-actor` → `Voice Actor`)
    /// rather than dropped.
    private static func fineVoiceTagLabel(_ raw: String) -> String {
        let slug = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
            .replacingOccurrences(of: " ", with: "-")
        switch slug {
        case "male": return AppLocalized("Male", comment: "Voice library tag: male voice")
        case "female": return AppLocalized("Female", comment: "Voice library tag: female voice")
        case "child", "children", "kid": return AppLocalized("Child", comment: "Voice library tag: child voice")
        case "teen", "teenager": return AppLocalized("Teenager", comment: "Voice library tag: teenage voice")
        case "young", "young-adult": return AppLocalized("Young Adult", comment: "Voice library tag: young adult voice")
        case "middle-aged", "middle-age": return AppLocalized("Middle Aged", comment: "Voice library tag: middle aged voice")
        case "elderly", "old", "senior": return AppLocalized("Elderly", comment: "Voice library tag: elderly voice")
        case "social-media": return AppLocalized("Social Media", comment: "Voice library category")
        case "advertisement", "advertising", "ads": return AppLocalized("Advertisement", comment: "Voice library category")
        case "characters-and-animation": return AppLocalized("Characters and Animation", comment: "Voice library category")
        case "entertainment-and-tv": return AppLocalized("Entertainment and TV", comment: "Voice library category")
        case "informative-and-educational": return AppLocalized("Informative and Educational", comment: "Voice library category")
        case "narrative-and-story", "narration": return AppLocalized("Narrative and Story", comment: "Voice library category")
        case "interactive-media": return AppLocalized("Interactive Media", comment: "Voice library category")
        case "healthcare": return AppLocalized("Healthcare", comment: "Voice library category")
        case "companions", "companion": return AppLocalized("Companions", comment: "Voice library category")
        case "education-training", "education-and-training": return AppLocalized("Education and Training", comment: "Voice library category")
        case "enterprise": return AppLocalized("Enterprise", comment: "Voice library category")
        case "original": return AppLocalized("Original", comment: "Voice library tag: original voice")
        case "character": return AppLocalized("Character", comment: "Voice library tag: character voice")
        case "animation": return AppLocalized("Animation", comment: "Voice library category")
        case "entertainment": return AppLocalized("Entertainment", comment: "Voice library category")
        // [batch24] Style words: localised so the subtitle reads (and
        // searches) in the app language — "Warm" showed untranslated
        // and searching 温柔 found nothing.
        case "warm": return AppLocalized("Warm", comment: "Voice library style: warm voice")
        case "gentle": return AppLocalized("Gentle", comment: "Voice library style: gentle voice")
        case "soft": return AppLocalized("Soft", comment: "Voice library style: soft voice")
        case "calm": return AppLocalized("Calm", comment: "Voice library style: calm voice")
        case "clear": return AppLocalized("Clear", comment: "Voice library style: clear voice")
        case "deep": return AppLocalized("Deep", comment: "Voice library style: deep voice")
        case "bright": return AppLocalized("Bright", comment: "Voice library style: bright voice")
        case "sweet": return AppLocalized("Sweet", comment: "Voice library style: sweet voice")
        case "mature": return AppLocalized("Mature", comment: "Voice library style: mature voice")
        case "energetic": return AppLocalized("Energetic", comment: "Voice library style: energetic voice")
        case "friendly": return AppLocalized("Friendly", comment: "Voice library style: friendly voice")
        case "professional": return AppLocalized("Professional", comment: "Voice library style: professional voice")
        case "serious": return AppLocalized("Serious", comment: "Voice library style: serious voice")
        case "playful": return AppLocalized("Playful", comment: "Voice library style: playful voice")
        case "cheerful": return AppLocalized("Cheerful", comment: "Voice library style: cheerful voice")
        case "narrator", "narration-voice": return AppLocalized("Narrator", comment: "Voice library style: narrator voice")
        case "voice-actor": return AppLocalized("Voice Actor", comment: "Voice library category: voice actor")
        default:
            // Already readable (contains CJK, or a capitalised phrase):
            // keep the vendor's own wording.
            if containsCJK(raw) || raw.contains(" ") { return raw }
            return slug.split(separator: "-")
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }
                .joined(separator: " ")
        }
    }

    /// [batch24] A short Chinese display title distilled from a
    /// FineVoice row's own subtitle fields — style + age + gender
    /// ("温柔中年女声", "沉稳中年男声"), else the first Chinese
    /// description clause ("声音温柔细腻"), else nil (keep the slug).
    /// Only composed from words the row itself carries; never an
    /// invented official name.
    private static func fineVoiceDerivedChineseTitle(row: [String: Any],
                                                     description: String?) -> String? {
        let gender = (firstString(row, ["gender"]) ?? "").lowercased()
        let genderWord: String? = switch gender {
        case "female", "woman", "girl": "女声"
        case "male", "man", "boy": "男声"
        default: nil
        }
        let age = (firstString(row, ["age"]) ?? "").lowercased()
            .replacingOccurrences(of: "_", with: "-")
            .replacingOccurrences(of: " ", with: "-")
        let ageWord: String = switch age {
        case "child", "children", "kid": "儿童"
        case "teen", "teenager": "少年"
        case "young", "young-adult": "青年"
        case "middle-aged", "middle-age": "中年"
        case "elderly", "old", "senior": "老年"
        default: ""
        }
        // Style from the style field, tags, then description keywords.
        let styleWords: [(String, String)] = [
            ("warm", "温柔"), ("gentle", "温柔"), ("soft", "轻柔"),
            ("calm", "沉稳"), ("clear", "清朗"), ("deep", "低沉"),
            ("bright", "明亮"), ("sweet", "甜美"), ("mature", "成熟"),
            ("energetic", "活力"), ("friendly", "亲切"),
            ("professional", "专业"), ("serious", "严谨"),
            ("playful", "俏皮"), ("cheerful", "开朗"),
        ]
        var haystack = [firstString(row, ["style"]) ?? ""]
        haystack += fineVoiceTags(row)
        if let description { haystack.append(description) }
        let joined = haystack.joined(separator: " ").lowercased()
        let styleWord = styleWords.first { joined.contains($0.0) }?.1
            ?? ["温柔", "轻柔", "沉稳", "清朗", "低沉", "甜美", "明亮",
                "成熟", "亲切", "开朗"].first { joined.contains($0) }
        if let genderWord {
            let composed = (styleWord ?? "") + ageWord + genderWord
            if composed.count >= 3 { return composed }
        }
        // No gender to anchor on: the first short Chinese clause of
        // the description reads better than a UUID.
        if let description, containsCJK(description) {
            let clause = description
                .split(whereSeparator: { "，。；、,.".contains($0) })
                .first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if (3...12).contains(clause.count), containsCJK(clause) {
                return clause
            }
        }
        return nil
    }

    /// [batch24] Local library search over every displayed field —
    /// title, vendor original name, description / category / gender /
    /// age / style / tags (the subtitle), language code and its
    /// localised name, id — with cross-language synonyms, so searching
    /// 女 / 温柔 matches a row whose fields say Female / Warm (and the
    /// reverse). Whitespace-separated terms must all match.
    static func catalogItemMatches(_ item: VoiceCatalogItem, query: String,
                                   appLanguage: String) -> Bool {
        let terms = query.lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !terms.isEmpty else { return true }
        let fields = [item.title, item.originalTitle, item.description,
                      item.language,
                      localizedLanguageName(item.language, appLanguage: appLanguage),
                      item.id]
            .joined(separator: "\n").lowercased()
        let synonyms: [String: [String]] = [
            "女": ["female", "woman", "girl"],
            "女声": ["female", "woman"],
            "男": ["male", "man", "boy"],
            "男声": ["male", "man"],
            "温柔": ["warm", "gentle", "soft"],
            "温暖": ["warm"],
            "轻柔": ["soft", "gentle"],
            "沉稳": ["calm", "steady"],
            "平静": ["calm"],
            "清朗": ["clear", "bright"],
            "清晰": ["clear"],
            "低沉": ["deep", "low"],
            "甜美": ["sweet"],
            "明亮": ["bright", "clear"],
            "成熟": ["mature"],
            "中年": ["middle aged", "middle-aged"],
            "青年": ["young"],
            "年轻": ["young"],
            "老年": ["elderly", "senior", "old"],
            "儿童": ["child", "kid"],
            "少年": ["teen"],
            "旁白": ["narrator", "narration", "narrative"],
            "叙事": ["narrative", "story"],
            "原创": ["original"],
            "配音": ["voice actor", "voice-actor"],
            "中文": ["chinese", "mandarin", "zh"],
            "英文": ["english"],
            "female": ["女"], "male": ["男"],
            "warm": ["温柔", "温暖"], "gentle": ["温柔", "轻柔"],
            "calm": ["沉稳", "平静"], "clear": ["清朗", "清晰"],
            "deep": ["低沉"], "sweet": ["甜美"],
        ]
        return terms.allSatisfy { term in
            fields.contains(term)
                || (synonyms[term] ?? []).contains { fields.contains($0) }
        }
    }

    /// A voice's language code as a name in the app language
    /// (`zh-CN` → 中文（中国） in a Chinese app), for the library row.
    /// Falls back to the raw code when it is not a recognisable locale.
    static func localizedLanguageName(_ language: String,
                                      appLanguage: String) -> String {
        let code = languageCodes(in: language).first ?? ""
        guard !code.isEmpty, code != "multi" else { return language }
        let locale = Locale(identifier: appLanguage)
        return locale.localizedString(forIdentifier: code) ?? language
    }

    private static func parseElevenVoices(_ data: Data) throws -> [VoiceCatalogItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "ElevenLabs",
                                                    detail: AppLocalized("no voice list in the response", comment: "Voice catalog parse failure"))
        }
        return rows.compactMap { row in
            guard let id = firstString(row, ["voice_id", "voiceId", "id"]) else { return nil }
            let labels = row["labels"] as? [String: Any] ?? [:]
            var descriptionParts: [String] = []
            if let category = firstString(row, ["category"]) { descriptionParts.append(category) }
            for key in ["accent", "gender", "age", "use_case", "descriptive"] {
                if let value = firstString(labels, [key]) { descriptionParts.append(value) }
            }
            if let text = firstString(row, ["description", "desc"]) { descriptionParts.append(text) }
            // [batch22-A] verified_languages carries the real language
            // list (labels.language is often absent); keep every code
            // so the library's language filter/priority can match any.
            let verified = (row["verified_languages"] as? [Any])?
                .compactMap { ($0 as? [String: Any]).flatMap {
                    firstString($0, ["language", "code"]) } } ?? []
            return VoiceCatalogItem(
                id: id,
                title: firstString(row, ["name", "title"]) ?? id,
                description: descriptionParts.joined(separator: " · "),
                language: firstString(labels, ["language"])
                    ?? (verified.isEmpty ? language(in: row)
                                         : verified.joined(separator: ", "))
                    ?? "",
                sampleURL: sampleURL(in: row))
        }
    }

    private static func parseAzureVoices(_ data: Data) throws -> [VoiceCatalogItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "Azure",
                                                    detail: AppLocalized("no voice list in the response", comment: "Voice catalog parse failure"))
        }
        let items = rows.compactMap { row -> VoiceCatalogItem? in
            guard let id = firstString(row, ["ShortName", "shortName", "id"]) else { return nil }
            var descriptionParts: [String] = []
            if let gender = firstString(row, ["Gender", "gender"]) { descriptionParts.append(gender) }
            if let styles = row["StyleList"] as? [Any] {
                let names = styles.compactMap { $0 as? String }.filter { !$0.isEmpty }
                if !names.isEmpty { descriptionParts.append(names.joined(separator: ", ")) }
            }
            return VoiceCatalogItem(
                id: id,
                title: firstString(row, ["DisplayName", "LocalName", "displayName"]) ?? id,
                description: descriptionParts.joined(separator: " · "),
                language: firstString(row, ["Locale", "locale"]) ?? "",
                sampleURL: nil)
        }
        // Hundreds of rows in vendor order are unbrowsable; group by locale.
        return items.sorted {
            ($0.language, $0.title.lowercased()) < ($1.language, $1.title.lowercased())
        }
    }

    private static func parseMinimaxVoices(_ data: Data) throws -> [VoiceCatalogItem] {
        // MiniMax reports failures inside a 200: base_resp.status_code != 0.
        if let obj = jsonValue(data) as? [String: Any],
           let base = obj["base_resp"] as? [String: Any],
           let code = firstNumber(base, ["status_code"]), code != 0 {
            throw VoiceCatalogError.http(
                vendor: "MiniMax", status: 200,
                message: firstString(base, ["status_msg", "message"]) ?? "status_code \(Int(code))")
        }
        guard let obj = jsonValue(data) as? [String: Any] else {
            throw VoiceCatalogError.invalidResponse(vendor: "MiniMax",
                                                    detail: AppLocalized("no voice list in the response", comment: "Voice catalog parse failure"))
        }
        let groups: [(String, String)] = [
            ("system_voice", AppLocalized("System voice",
                                          comment: "MiniMax voice library group: built-in voices")),
            ("voice_cloning", AppLocalized("Cloned voice",
                                           comment: "MiniMax voice library group: voices cloned by the account")),
            ("voice_generation", AppLocalized("Generated voice",
                                              comment: "MiniMax voice library group: voices generated by the account")),
        ]
        var items: [VoiceCatalogItem] = []
        var seen = Set<String>()
        for (key, groupLabel) in groups {
            guard let rows = obj[key] as? [Any] else { continue }
            for case let row as [String: Any] in rows {
                guard let id = firstString(row, ["voice_id", "voiceId", "id"]),
                      seen.insert(id).inserted else { continue }
                var descriptionParts = [groupLabel]
                if let descriptions = row["description"] as? [Any] {
                    descriptionParts += descriptions.compactMap { $0 as? String }
                        .filter { !$0.isEmpty }
                } else if let text = firstString(row, ["description", "desc"]) {
                    descriptionParts.append(text)
                }
                items.append(VoiceCatalogItem(
                    id: id,
                    title: firstString(row, ["voice_name", "voiceName", "name"]) ?? id,
                    description: descriptionParts.joined(separator: " · "),
                    language: language(in: row) ?? "",
                    sampleURL: sampleURL(in: row)))
            }
        }
        return items
    }

    // MARK: Model-list parsers (internal for the standalone tests)

    /// OpenAI-shaped `{"data":[{"id":...}]}`: speech models only, unless
    /// none carry a speech marker (a relay's own naming), in which case
    /// the full list is returned for the user to pick from.
    static func parseOpenAIModels(_ data: Data) throws -> [VoiceModelItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "OpenAI",
                                                    detail: AppLocalized("no model list in the response", comment: "Voice catalog parse failure"))
        }
        let all = modelItems(rows)
        let speech = all.filter { $0.id.lowercased().contains("tts") }
        return speech.isEmpty ? all : speech
    }

    /// ElevenLabs `[{model_id, name, can_do_text_to_speech, ...}]`.
    static func parseElevenModels(_ data: Data) throws -> [VoiceModelItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "ElevenLabs",
                                                    detail: AppLocalized("no model list in the response", comment: "Voice catalog parse failure"))
        }
        return rows.compactMap { row in
            // Voice-changer / realtime models cannot do TTS.
            if let can = row["can_do_text_to_speech"] as? NSNumber,
               isBool(can), !can.boolValue { return nil }
            guard let id = firstString(row, ["model_id", "modelId", "id"]) else { return nil }
            return VoiceModelItem(
                id: id,
                title: firstString(row, ["name", "title"]) ?? id,
                description: firstString(row, ["description", "desc"]) ?? "")
        }
    }

    /// MiMo OpenAI-shaped list, TTS models only.
    static func parseMimoModels(_ data: Data) throws -> [VoiceModelItem] {
        guard let rows = rows(in: data) else {
            throw VoiceCatalogError.invalidResponse(vendor: "MiMo",
                                                    detail: AppLocalized("no model list in the response", comment: "Voice catalog parse failure"))
        }
        return modelItems(rows).filter { $0.id.lowercased().contains("tts") }
    }

    /// Alibaba native catalog page: `{"output":{"models":[{model,...}],
    /// "total":n}}` (envelope read defensively). `hasMore` follows the
    /// page size / total when the reply carries them.
    static func parseAlibabaModels(_ data: Data) throws
        -> (items: [VoiceModelItem], hasMore: Bool) {
        guard let obj = jsonValue(data) as? [String: Any] else {
            throw VoiceCatalogError.invalidResponse(vendor: "Alibaba Bailian",
                                                    detail: AppLocalized("no model list in the response", comment: "Voice catalog parse failure"))
        }
        if let code = firstString(obj, ["code"]), code != "200",
           let message = firstString(obj, ["message", "msg"]) {
            throw VoiceCatalogError.http(vendor: "Alibaba Bailian", status: 200,
                                         message: "\(code): \(message)")
        }
        let rows = modelRows(in: obj) ?? []
        let items = rows.compactMap { row -> VoiceModelItem? in
            guard let id = firstString(row, ["model", "id", "name", "model_id"]) else { return nil }
            let lower = id.lowercased()
            guard lower.hasPrefix("cosyvoice-")
                    || (lower.contains("-tts") && !lower.contains("realtime")) else { return nil }
            return VoiceModelItem(
                id: id,
                title: firstString(row, ["model_name", "display_name", "title"]) ?? id,
                description: firstString(row, ["description", "desc"]) ?? "")
        }
        let total = firstNumber(obj, ["total", "total_count"])
            ?? (obj["output"] as? [String: Any]).flatMap { firstNumber($0, ["total", "total_count"]) }
        let hasMore = rows.count >= 100 && (total == nil || total! > Double(rows.count))
        return (items, hasMore)
    }

    /// Deepgram `{"tts":[{canonical_name, name, languages, metadata}]}`.
    static func parseDeepgramVoices(_ data: Data) throws -> [VoiceCatalogItem] {
        guard let obj = jsonValue(data) as? [String: Any],
              let rows = (obj["tts"] as? [Any])?.compactMap({ $0 as? [String: Any] }) else {
            throw VoiceCatalogError.invalidResponse(vendor: "Deepgram",
                                                    detail: AppLocalized("no TTS model list in the response", comment: "Voice catalog parse failure"))
        }
        return rows.compactMap { row in
            guard let id = firstString(row, ["canonical_name", "canonicalName", "name", "id"])
            else { return nil }
            let metadata = row["metadata"] as? [String: Any] ?? [:]
            var parts: [String] = []
            if let arch = firstString(row, ["architecture"]) { parts.append(arch) }
            for key in ["accent", "gender"] {
                if let value = firstString(metadata, [key]) { parts.append(value) }
            }
            if let useCases = metadata["use_cases"] as? [Any] {
                parts += useCases.compactMap { $0 as? String }.filter { !$0.isEmpty }
            }
            let languages = (row["languages"] as? [Any])?
                .compactMap { $0 as? String }.filter { !$0.isEmpty } ?? []
            return VoiceCatalogItem(
                id: id,
                title: firstString(row, ["name"]) ?? id,
                description: parts.joined(separator: " · "),
                language: languages.joined(separator: ", "),
                sampleURL: sampleURL(in: metadata) ?? sampleURL(in: row))
        }
    }

    /// Deepgram `{"projects":[{project_id, ...}]}`.
    static func parseDeepgramProjectIds(_ data: Data) -> [String] {
        guard let obj = jsonValue(data) as? [String: Any],
              let rows = (obj["projects"] as? [Any])?.compactMap({ $0 as? [String: Any] })
        else { return [] }
        return rows.compactMap { firstString($0, ["project_id", "projectId", "id"]) }
    }

    /// Deepgram `{"balances":[{amount, units, ...}]}`.
    static func parseDeepgramBalances(_ data: Data) -> [(units: String, amount: Double)] {
        guard let obj = jsonValue(data) as? [String: Any],
              let rows = (obj["balances"] as? [Any])?.compactMap({ $0 as? [String: Any] })
        else { return [] }
        return rows.compactMap { row in
            guard let amount = firstNumber(row, ["amount", "balance"]) else { return nil }
            return (units: firstString(row, ["units", "unit", "currency"]) ?? "USD",
                    amount: amount)
        }
    }

    private static func modelItems(_ rows: [[String: Any]]) -> [VoiceModelItem] {
        var seen = Set<String>()
        return rows.compactMap { row in
            guard let id = firstString(row, ["id", "model", "model_id", "name"]),
                  seen.insert(id).inserted else { return nil }
            return VoiceModelItem(
                id: id,
                title: firstString(row, ["display_name", "title"]) ?? id,
                description: firstString(row, ["description", "desc", "owned_by"]) ?? "")
        }
    }

    /// The model row array wherever the native catalog envelope put it
    /// (`output.models`, `data.models`, `models`, ...), one level deep.
    private static func modelRows(in obj: [String: Any]) -> [[String: Any]]? {
        func asRows(_ value: Any?) -> [[String: Any]]? {
            (value as? [Any])?.compactMap { $0 as? [String: Any] }
        }
        if let rows = asRows(obj["models"]) { return rows }
        for key in ["output", "data", "result"] {
            if let inner = obj[key] as? [String: Any] {
                if let rows = asRows(inner["models"]) ?? asRows(inner["data"])
                    ?? asRows(inner["items"]) { return rows }
            }
            if let rows = asRows(obj[key]) { return rows }
        }
        return nil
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
                                                    detail: AppLocalized("no voice id in the response", comment: "Voice clone parse failure"))
        }
        let id = firstString(obj, ["_id", "id", "modelId", "model_id", "name", "modelName"]) ?? fallbackId
        guard let id else {
            throw VoiceCatalogError.invalidResponse(vendor: vendor,
                                                    detail: AppLocalized("no voice id in the response", comment: "Voice clone parse failure"))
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
        // [batch21-F] Labels localized: "remaining 8000, total 8000" was
        // English inside an otherwise Chinese credit line.
        let figures: [([String], (String) -> String)] = [
            (["remaining", "remainingCredit", "remaining_credit", "balance", "credit"],
             { AppLocalized("remaining \($0)", comment: "Fish Audio package remaining figure") }),
            (["total", "totalCredit", "total_credit", "amount", "quota"],
             { AppLocalized("total \($0)", comment: "Fish Audio package total figure") }),
            (["used", "usedCredit", "used_credit"],
             { AppLocalized("used \($0)", comment: "Fish Audio package used figure") }),
        ]
        for (keys, label) in figures {
            if let value = firstNumber(obj, keys) {
                parts.append(label(formatNumber(value)))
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

// MARK: - FineVoice site account API  [batch20]
//
// FineVoice's documented API (apis.finevoice.ai) has no check-in, points,
// character-balance or redemption endpoint. The finevoice.ai website
// itself does, on its own first-party hosts (aivoiceover.fineshare.net /
// usage.fineshare.net), authenticated with the SAME Bearer token the TTS
// API uses — verified by static analysis of a third-party plugin that
// calls them (~/workspace/pkc-reverse/REPORT.md, 2027-01-01). Minis calls
// those official hosts directly with the user's own token from the
// Keychain (entered once, shared with TTS); it never routes through any
// third-party proxy. These are undocumented site endpoints and may break
// when the site changes — every failure surfaces the site's own message.
//
//   check-in : GET  aivoiceover.fineshare.net/api/checkin
//              error.code "0001" = success (acquiredCredits);
//              message "You have already checked in today" = already done
//   points   : GET  aivoiceover.fineshare.net/api/getcredits
//              error.code "0000" = success (credits)
//   redeem   : POST aivoiceover.fineshare.net/api/redemptioncredits
//              {"type":"chars","limitId":102,"count":n} — limitId 102 is
//              the one confirmed tier: 250 points → 10,000 characters
//              per count. Other tiers are unknown and not invented.
//              error.code "0001" = success (usedCredits/availableCredits)
//   chars    : POST usage.fineshare.net/api/getmyusage {"appId":"107"}
//              error.code "0001"; usage[] entry featureid "22" carries
//              total_count / available_count.

enum FineVoiceSiteAPI {
    struct CheckInResult: Equatable {
        /// Points granted by this check-in; nil when already checked in.
        var acquiredCredits: Int?
        var alreadyCheckedIn: Bool
    }

    struct CharacterUsage: Equatable {
        var total: Int
        var available: Int
    }

    struct RedemptionResult: Equatable {
        var usedCredits: Int?
        var availableCredits: Int?
    }

    /// Points cost / characters granted for one confirmed redemption unit.
    static let redemptionPointsPerUnit = 250
    static let redemptionCharsPerUnit = 10_000

    /// The token exactly as the site expects it in `Bearer <token>`.
    /// Users copy the JWT (ey…) from finevoice.ai, sometimes with the
    /// "Bearer " prefix, surrounding quotes, or line-wrap whitespace
    /// included; sending any of that verbatim makes every site call
    /// fail auth while looking like a site problem. A JWT contains no
    /// whitespace, so stripping it can only repair a paste.
    static func normalizedToken(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count >= 2,
           (t.hasPrefix("\"") && t.hasSuffix("\""))
            || (t.hasPrefix("'") && t.hasSuffix("'")) {
            t = String(t.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while t.lowercased().hasPrefix("bearer ") || t.lowercased() == "bearer" {
            t = String(t.dropFirst("bearer".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    static func checkIn(token: String, providerId: String?) async throws -> CheckInResult {
        let (obj, status) = try await siteRequest(
            url: "https://aivoiceover.fineshare.net/api/checkin",
            method: "GET", token: token, providerId: providerId,
            referer: "https://finevoice.ai/", platform: "Windows",
            cacheHeaders: true, clientHeader: false, body: nil)
        let (code, message) = errorFields(obj)
        if code == "0001" {
            return CheckInResult(acquiredCredits: intField(obj, "acquiredCredits"),
                                 alreadyCheckedIn: false)
        }
        if let message,
           message.localizedCaseInsensitiveContains("already checked in")
            || message.contains("已签到") || message.contains("已经签到") {
            return CheckInResult(acquiredCredits: nil, alreadyCheckedIn: true)
        }
        throw siteError(status: status, code: code, message: message)
    }

    static func credits(token: String, providerId: String?) async throws -> Int {
        let (obj, status) = try await siteRequest(
            url: "https://aivoiceover.fineshare.net/api/getcredits",
            method: "GET", token: token, providerId: providerId,
            referer: "https://finevoice.fineshare.net/", platform: "Windows",
            cacheHeaders: true, clientHeader: false, body: nil)
        let (code, message) = errorFields(obj)
        guard code == "0000", let credits = intField(obj, "credits") else {
            throw siteError(status: status, code: code, message: message)
        }
        return credits
    }

    static func redeemCharacters(token: String, count: Int,
                                 providerId: String?) async throws -> RedemptionResult {
        // Literal body, byte-identical to the verified plugin request
        // (key order included); limitId 102 is the one confirmed tier.
        let body = "{\"type\":\"chars\",\"limitId\":102,\"count\":\(max(1, count))}"
        let (obj, status) = try await siteRequest(
            url: "https://aivoiceover.fineshare.net/api/redemptioncredits",
            method: "POST", token: token, providerId: providerId,
            referer: "https://finevoice.fineshare.net/", platform: "macOS",
            cacheHeaders: false, clientHeader: true, body: body)
        let (code, message) = errorFields(obj)
        guard code == "0001" else {
            throw siteError(status: status, code: code, message: message)
        }
        return RedemptionResult(usedCredits: intField(obj, "usedCredits"),
                                availableCredits: intField(obj, "availableCredits"))
    }

    static func characterUsage(token: String,
                               providerId: String?) async throws -> CharacterUsage {
        let (obj, status) = try await siteRequest(
            url: "https://usage.fineshare.net/api/getmyusage",
            method: "POST", token: token, providerId: providerId,
            referer: "https://finevoice.fineshare.net/", platform: "macOS",
            cacheHeaders: false, clientHeader: true, body: "{\"appId\":\"107\"}")
        let (code, message) = errorFields(obj)
        guard code == "0001" else {
            throw siteError(status: status, code: code, message: message)
        }
        let rows = usageRows(obj)
        guard let row = rows.first(where: { fieldString($0, "featureid") == "22" }),
              let total = intField(row, "total_count"),
              let available = intField(row, "available_count") else {
            throw VoiceCatalogError.invalidResponse(
                vendor: "FineVoice",
                detail: AppLocalized("character usage (feature 22) not in response",
                                     comment: "FineVoice site usage parse failure"))
        }
        return CharacterUsage(total: total, available: available)
    }

    // MARK: Plumbing

    /// Failure carrying the real HTTP status plus the site's own
    /// code/message, so a rejection is diagnosable from the notice
    /// alone (expired token vs WAF vs site change look different).
    private static func siteError(status: Int, code: String?,
                                  message: String?) -> VoiceCatalogError {
        let detail: String
        switch (code, message) {
        case let (code?, message?) where !message.isEmpty:
            detail = "\(code): \(message)"
        case let (_, message?) where !message.isEmpty:
            detail = message
        case let (code?, _):
            detail = code
        default:
            detail = AppLocalized(
                "the FineVoice site rejected the request (the token may have expired — get a new one at finevoice.ai)",
                comment: "FineVoice site API failure without a site message")
        }
        return .http(vendor: "FineVoice", status: status, message: detail)
    }

    /// `error.code` / `error.message`, tolerating the shapes a site
    /// change could plausibly produce: code as a JSON number (1) or an
    /// unpadded string ("1") instead of "0001", fields at the top level
    /// or under `data`, `msg` instead of `message`. Normalizing the
    /// code to the zero-padded form keeps success detection exact —
    /// only the verified success codes ever count as success.
    private static func errorFields(_ obj: [String: Any]) -> (code: String?, message: String?) {
        let scopes: [[String: Any]] = [obj,
                                       obj["error"] as? [String: Any],
                                       obj["data"] as? [String: Any],
                                       (obj["data"] as? [String: Any])?["error"] as? [String: Any]]
            .compactMap { $0 }
        var code: String?
        var message: String?
        for scope in scopes {
            if code == nil {
                for key in ["code", "errorCode", "error_code"] {
                    if let raw = fieldString(scope, key) {
                        code = normalizedCode(raw)
                        break
                    }
                }
            }
            if message == nil {
                for key in ["message", "msg", "error_description", "errorMessage"] {
                    if let raw = scope[key] as? String,
                       !raw.trimmingCharacters(in: .whitespaces).isEmpty {
                        message = raw
                        break
                    }
                }
            }
        }
        return (code, message)
    }

    private static func normalizedCode(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if let n = Int(t), t.allSatisfy({ $0.isNumber }) {
            return String(format: "%04d", n)
        }
        return t
    }

    /// A field as a string whether the JSON carried a string or a
    /// number (featureid "22" vs 22, code "0001" vs 1).
    private static func fieldString(_ obj: [String: Any], _ key: String) -> String? {
        if let s = obj[key] as? String { return s }
        if let n = obj[key] as? NSNumber { return n.stringValue }
        return nil
    }

    private static func intField(_ obj: [String: Any], _ key: String) -> Int? {
        for scope in [obj, obj["data"] as? [String: Any],
                      obj["result"] as? [String: Any]].compactMap({ $0 }) {
            if let n = scope[key] as? NSNumber { return n.intValue }
            if let s = scope[key] as? String, let v = Int(s) { return v }
        }
        return nil
    }

    private static func usageRows(_ obj: [String: Any]) -> [[String: Any]] {
        if let rows = obj["usage"] as? [[String: Any]] { return rows }
        if let data = obj["data"] as? [String: Any],
           let rows = data["usage"] as? [[String: Any]] { return rows }
        return []
    }

    /// One request to a fineshare.net site host, with the header set
    /// verified against the plugin that calls these endpoints
    /// (pkc-reverse fv_checkin.txt / fv_credits.txt) [batch21-C]:
    ///   • GET check-in/points: Accept, Accept-Language
    ///     "zh-CN,zh;q=0.9", Authorization, Cache-Control/Pragma
    ///     no-cache, Priority "u=1, i", Sec-CH-UA (Chrome 131),
    ///     Sec-CH-UA-Mobile ?0, Sec-CH-UA-Platform "Windows",
    ///     Sec-Fetch-*, Referer, Referrer-Policy. No `client`, no
    ///     Content-Type, and no User-Agent override (the plugin sends
    ///     the platform default; batch20's invented Chrome/Windows UA
    ///     disagreed with its own Sec-CH-UA and is removed).
    ///   • POST redeem/usage: same minus the cache headers, platform
    ///     "macOS", plus `client: tts` and Content-Type
    ///     application/json, with the literal JSON body.
    /// Deliberately NOT VoiceVendorCatalog's `request`: site replies
    /// always carry an `error` envelope, even on success, so the caller
    /// interprets `error.code` itself. Non-2xx replies are parsed too —
    /// their body carries the site's message, which must reach the user
    /// with the HTTP status instead of being discarded.
    private static func siteRequest(url urlString: String, method: String,
                                    token: String, providerId: String?,
                                    referer: String, platform: String,
                                    cacheHeaders: Bool, clientHeader: Bool,
                                    body: String?) async throws -> ([String: Any], Int) {
        let normalized = normalizedToken(token)
        guard !normalized.isEmpty else {
            throw VoiceCatalogError.missingAPIKey(vendor: "FineVoice")
        }
        guard let url = URL(string: urlString) else {
            throw VoiceCatalogError.invalidResponse(vendor: "FineVoice", detail: AppLocalized("invalid URL", comment: "FineVoice site API: bad URL"))
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("Bearer \(normalized)", forHTTPHeaderField: "Authorization")
        if clientHeader { req.setValue("tts", forHTTPHeaderField: "client") }
        if body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if cacheHeaders {
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            req.setValue("no-cache", forHTTPHeaderField: "Pragma")
        }
        req.setValue("u=1, i", forHTTPHeaderField: "Priority")
        req.setValue("\"Google Chrome\";v=\"131\", \"Chromium\";v=\"131\", \"Not_A Brand\";v=\"24\"",
                     forHTTPHeaderField: "Sec-CH-UA")
        req.setValue("?0", forHTTPHeaderField: "Sec-CH-UA-Mobile")
        req.setValue("\"\(platform)\"", forHTTPHeaderField: "Sec-CH-UA-Platform")
        req.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
        req.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
        req.setValue("same-site", forHTTPHeaderField: "Sec-Fetch-Site")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue("strict-origin-when-cross-origin", forHTTPHeaderField: "Referrer-Policy")
        if let body { req.httpBody = Data(body.utf8) }
        let tag = providerId.map { NetworkSessionFactory.tag(forProvider: $0) }
            ?? NetworkSessionFactory.ambientTag
        // [batch22-A] *.fineshare.net chain completion (Sectigo R46
        // anchor + full evaluation); see FineShareTrustDelegate.
        let session = NetworkSessionFactory.session(
            "finevoice-site", tag: tag, delegate: FineShareTrustDelegate.shared, make: {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 60
            return config
        })
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // [batch22-A] The R46 anchor above should make the genuine
            // chain validate on old iOS; a TLS failure here means the
            // presented chain still did not validate — the diagnosis
            // says that, instead of blaming the account or the proxy
            // setup by default.
            throw VoiceCatalogError.transport(
                vendor: "FineVoice",
                message: FineVoiceTLSDiagnostic.message(host: url.host, error: error)
                    ?? error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw VoiceCatalogError.invalidResponse(vendor: "FineVoice",
                                                    detail: AppLocalized("non-HTTP response", comment: "Voice catalog: non-HTTP reply"))
        }
        let status = http.statusCode
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if (200..<300).contains(status) { return (obj, status) }
            let (code, message) = errorFields(obj)
            throw siteError(status: status, code: code,
                            message: message ?? bodySnippet(data))
        }
        // Not JSON (WAF/HTML error page, empty body…): surface the
        // status and a short body excerpt instead of "not JSON".
        if (200..<300).contains(status) {
            throw VoiceCatalogError.invalidResponse(
                vendor: "FineVoice",
                detail: "HTTP \(status): \(bodySnippet(data) ?? AppLocalized("response was not JSON", comment: "FineVoice site API non-JSON reply"))")
        }
        throw VoiceCatalogError.http(vendor: "FineVoice", status: status,
                                     message: bodySnippet(data))
    }

    private static func bodySnippet(_ data: Data) -> String? {
        guard let raw = String(data: data, encoding: .utf8) else { return nil }
        let flat = raw.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !flat.isEmpty else { return nil }
        return String(flat.prefix(200))
    }
}
