import SwiftUI
import AVFoundation
import UIKit
import UniformTypeIdentifiers

// MARK: - TTS vendor settings  [T-tts-vendor-settings]
//
// Vendor-specific sections embedded in ShadowVoiceProviderDetailView: the
// voice library (official API or built-in static table), the speech-model
// picker (online model list where the vendor publishes one — OpenAI,
// ElevenLabs, MiMo, Alibaba; fixed official list + manual entry for Fish,
// MiniMax and Doubao; Deepgram's voice-models are its library) and
// synthesis parameters for Fish Audio, FineVoice, ElevenLabs, Azure,
// MiniMax, OpenAI (and OpenAI-shaped relays), Xiaomi MiMo, Alibaba
// Bailian, Doubao, Deepgram and iFlytek.
// Credits & rewards are NOT here [batch22-C]: the Shadow page's single
// ProviderQuotaSection carries every vendor's quota (Fish wallet,
// Deepgram balances, FineVoice points / characters / check-in /
// redemption in-page via FineVoiceSiteAPI [batch21-B], iFlytek's
// console link, Fish's official rewards page link), so no balance is
// shown twice and every voice page has it in the same position. Voice
// cloning stays Fish / FineVoice only.
//
// The network / persistence layer is VoiceVendorCatalog.swift (backend):
//   VoiceCatalogItem { id, title, description, language, sampleURL }
//   VoiceCatalogError { message }
//   VoiceVendorCatalog.fishVoices / fishCredit / fishClone / fishModelState
//   VoiceVendorCatalog.fineVoices / fineClone / fineModelState
//   VoiceVendorCatalog.elevenVoices / azureVoices / minimaxVoices
//   VoiceVendorCatalog.openAIVoices / mimoVoices / alibabaVoices / doubaoVoices
//   VoiceVendorCatalog.deepgramVoices / deepgramBalance / xunfeiVoices
//   VoiceVendorCatalog.openAIModels / elevenModels / mimoModels / alibabaModels
//   VoiceVendorSettings.load(instanceId:) / save(instanceId:)
// This file is UI only; it never invents balances, points or check-in
// results. FineVoice's documented API has no check-in / points /
// character endpoint, so those run in-page through the finevoice.ai
// site API (FineVoiceSiteAPI, batch20) instead of jumping to the
// rewards web page [batch21-B].

// MARK: - Vendor detection

enum VoiceServiceVendorKind: Equatable {
    case fishAudio
    case fineVoice
    case elevenLabs
    case azure
    case minimax
    case openAI
    case mimo
    case alibaba
    case doubao
    case deepgram
    case xunfei

    /// By the instance's voice routing (customVoiceVendor), with the base
    /// URL as a fallback for instances the routing does not classify.
    /// `generic` routing is OpenAI itself (api.openai.com, or no custom base
    /// URL) or an OpenAI-shaped relay — both speak the OpenAI voice list.
    /// Vendors without sections here (Groq, Zhipu) stay nil, so the
    /// Shadow page shows no vendor sections for them.
    init?(instance: ProviderInstance) {
        switch instance.customVoiceVendor {
        case .fishAudio: self = .fishAudio
        case .fineVoice: self = .fineVoice
        case .elevenLabs: self = .elevenLabs
        case .azureTTS: self = .azure
        case .minimax: self = .minimax
        case .mimo: self = .mimo
        case .alibaba: self = .alibaba
        case .doubao: self = .doubao
        case .deepgram: self = .deepgram
        case .xunfei: self = .xunfei
        case .generic: self = .openAI
        case .groq, .zhipu:
            return nil
        case nil:
            let base = (instance.effectiveCustomBaseURL ?? "").lowercased()
            if base.contains("fish.audio") {
                self = .fishAudio
            } else if base.contains("finevoice") {
                self = .fineVoice
            } else if base.contains("elevenlabs") {
                self = .elevenLabs
            } else if base.contains("tts.speech.microsoft.com") {
                self = .azure
            } else if base.contains("minimax") {
                self = .minimax
            } else if base.contains("xiaomimimo") {
                self = .mimo
            } else if BailianEndpoint.matches(base) {
                self = .alibaba
            } else if base.contains("openspeech.bytedance") || base.contains("volcano") {
                self = .doubao
            } else if base.contains("deepgram") {
                self = .deepgram
            } else if base.contains("xfyun") {
                self = .xunfei
            } else if base.contains("api.openai.com") {
                self = .openAI
            } else {
                return nil
            }
        }
    }

    var displayName: String {
        switch self {
        case .fishAudio: return "Fish Audio"
        case .fineVoice: return "FineVoice"
        case .elevenLabs: return "ElevenLabs"
        case .azure: return "Azure"
        case .minimax: return "MiniMax"
        case .openAI: return "OpenAI"
        case .mimo: return "MiMo"
        case .alibaba: return "Alibaba Bailian"
        case .doubao: return "Doubao"
        case .deepgram: return "Deepgram"
        case .xunfei: return "iFlytek"
        }
    }

    /// The matching imported-pack vendor: this page shows only its own
    /// packs; the other vendor's packs wait on that provider's page. Only
    /// Fish / FineVoice packs exist.
    var importedVendor: ImportedVoiceVendor? {
        switch self {
        case .fishAudio: return .fish
        case .fineVoice: return .fine
        default: return nil
        }
    }

    /// Official check-in / rewards / claim page, for vendors with no
    /// in-app check-in. FineVoice is deliberately absent [batch21-B]:
    /// its check-in / points / characters / redemption run in-page
    /// through FineVoiceSiteAPI, never by jumping to the rewards page.
    var rewardsURL: URL? {
        switch self {
        case .fishAudio: return URL(string: "https://fish.audio/app/claim/startup-fae25d4e87/")!
        default: return nil
        }
    }

    // [batch22-C] No consoleURL here: the quota section's own console
    // link (QuotaConsoleLink) already covers Deepgram / iFlytek / Fish.

    /// The built-in voice table, for vendors with no list endpoint; nil when
    /// the library comes from the vendor's API.
    var staticVoices: [VoiceCatalogItem]? {
        switch self {
        case .openAI: return VoiceVendorCatalog.openAIVoices
        case .mimo: return VoiceVendorCatalog.mimoVoices
        case .alibaba: return VoiceVendorCatalog.alibabaVoices
        case .doubao: return VoiceVendorCatalog.doubaoVoices
        case .xunfei: return VoiceVendorCatalog.xunfeiVoices
        default: return nil
        }
    }

    /// Whether browsing the library needs the instance's API key (the static
    /// tables browse without one; previewing still synthesizes with it).
    var libraryNeedsKey: Bool { staticVoices == nil }

    /// Fish searches on the server (`title`); FineVoice and every
    /// other vendor's list is searched locally over what was loaded.
    /// [batch24] FineVoice's server `keyword` is not used at all: it
    /// matches names only and, for a Chinese query, returns the
    /// unfiltered page instead of an empty one — so the old
    /// empty-reply fallback never fired and searching 女 / 温柔
    /// showed the whole library. FineVoice now pages the unfiltered
    /// library and filters locally over every displayed field.
    var searchesLocally: Bool { self != .fishAudio && self != .fineVoice }

    /// [batch24] Search-field placeholder hinting what this library's
    /// search actually covers, per vendor. The system search field
    /// renders it translucent, hides it while typing, and restores it
    /// when the field empties.
    var searchPrompt: String {
        switch self {
        case .fineVoice:
            return AppLocalized("Search name, description or keywords, e.g. gentle female voice",
                                comment: "FineVoice library search placeholder")
        case .fishAudio:
            return AppLocalized("Search voice titles, e.g. gentle female narrator",
                                comment: "Fish Audio library search placeholder")
        case .azure:
            return AppLocalized("Search name, language or style, e.g. Xiaoxiao or zh-CN",
                                comment: "Azure voice library search placeholder")
        case .elevenLabs, .minimax, .deepgram:
            return AppLocalized("Search name or description, e.g. calm narrator",
                                comment: "Voice library search placeholder")
        case .openAI, .mimo, .alibaba, .doubao, .xunfei:
            return AppLocalized("Search name or description, e.g. gentle female voice",
                                comment: "Static voice library search placeholder")
        }
    }

    /// [batch22-A] Whether the library offers the language scheme
    /// (app-language-first toggle + language-code filter). Fish and
    /// FineVoice filter on the server; Azure / ElevenLabs / Deepgram
    /// and the static tables carry per-voice language data and filter
    /// locally. OpenAI's fixed voices and MiniMax's get_voice reply
    /// carry no language at all, so they keep no language filter
    /// instead of filtering on empty data.
    var supportsLanguageFilter: Bool {
        switch self {
        case .openAI, .minimax: return false
        default: return true
        }
    }

    /// Fish / FineVoice paginate and take a server `language`
    /// parameter; the other language-filtered libraries load whole
    /// and apply the same rules locally.
    var filtersLanguageOnServer: Bool {
        self == .fishAudio || self == .fineVoice
    }

    /// [batch21-B] The official default speech models the availability
    /// test lists (plus the user's manual models). Vendors whose voice
    /// IS the model list their default voice-models instead; FineVoice
    /// has none (its seeded entry is a placeholder), so only manual ids
    /// and added voices can be tested there.
    var defaultModels: [String] {
        switch self {
        case .fishAudio: return VoiceVendorSettings.fishModels
        case .openAI: return VoiceVendorSettings.openAIModels
        case .elevenLabs: return VoiceVendorSettings.elevenModels
        case .minimax: return VoiceVendorSettings.minimaxModels.filter { !$0.isEmpty }
        case .doubao: return VoiceVendorSettings.doubaoModels.filter { !$0.isEmpty }
        case .mimo: return VoiceVendorSettings.mimoModels.filter { !$0.isEmpty }
        case .alibaba: return VoiceVendorSettings.alibabaModels.filter { !$0.isEmpty }
        case .deepgram: return ["aura-asteria-en", "aura-luna-en", "aura-orion-en"]
        case .azure: return ["zh-CN-XiaoxiaoNeural", "en-US-JennyNeural"]
        case .xunfei: return ["xiaoyan", "aisjiuxu"]
        case .fineVoice: return []
        }
    }

    /// Whether synthesis reads the speech model from the instance
    /// settings (the model picker), as opposed to the voice entry itself
    /// being the model (FineVoice / Azure / Deepgram / iFlytek).
    var hasSettingsModel: Bool {
        switch self {
        case .fishAudio, .openAI, .elevenLabs, .minimax, .doubao, .mimo, .alibaba:
            return true
        case .fineVoice, .azure, .deepgram, .xunfei:
            return false
        }
    }

    /// The settings model currently selected for this vendor ("" = the
    /// auto / match-voice option, or no settings model at all).
    func currentModel(in settings: VoiceVendorSettings) -> String {
        switch self {
        case .fishAudio: return settings.fishModel
        case .openAI: return settings.openAIModel
        case .elevenLabs: return settings.elevenModel
        case .minimax: return settings.minimaxModel
        case .doubao: return settings.doubaoModel
        case .mimo: return settings.mimoModel
        case .alibaba: return settings.alibabaModel
        case .fineVoice, .azure, .deepgram, .xunfei: return ""
        }
    }

    func setCurrentModel(_ model: String, in settings: inout VoiceVendorSettings) {
        switch self {
        case .fishAudio: settings.fishModel = model
        case .openAI: settings.openAIModel = model
        case .elevenLabs: settings.elevenModel = model
        case .minimax: settings.minimaxModel = model
        case .doubao: settings.doubaoModel = model
        case .mimo: settings.mimoModel = model
        case .alibaba: settings.alibabaModel = model
        case .fineVoice, .azure, .deepgram, .xunfei: break
        }
    }

    /// A known voice to synthesize the model-availability test with when
    /// the user has not added one of their own yet. Nil where no public
    /// default voice exists (Fish model entries speak their own default
    /// voice; FineVoice needs a picked voice).
    var fallbackTestVoice: String? {
        switch self {
        case .openAI: return "alloy"
        case .elevenLabs: return "21m00Tcm4TlvDq8ikWAM"  // Rachel (premade)
        case .minimax: return "female-shaonv"
        case .doubao: return "zh_female_cancan_uranus_bigtts"
        case .mimo: return "mimo_default"
        case .alibaba: return "longxiaochun_v2"
        case .fishAudio, .fineVoice, .azure, .deepgram, .xunfei: return nil
        }
    }
}

// MARK: - Shared helpers

/// Key + base URL for one catalog request, read at request time (never in a
/// view body — the Keychain is not a render dependency).
struct VoiceVendorCredentials {
    let key: String
    let baseURL: String
    /// Instance id, so catalog requests follow that instance's network route.
    let providerId: String

    static func load(instance: ProviderInstance?) -> VoiceVendorCredentials? {
        guard let instance,
              let raw = ProviderKeychainHelper.loadAPIKey(instanceId: instance.id) else { return nil }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return VoiceVendorCredentials(key: key, baseURL: instance.effectiveCustomBaseURL ?? "",
                                      providerId: instance.id)
    }

    static func hasKey(instanceId: String) -> Bool {
        guard let raw = ProviderKeychainHelper.loadAPIKey(instanceId: instanceId) else { return false }
        return !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

func voiceCatalogErrorMessage(_ error: Error) -> String {
    if let catalogError = error as? VoiceCatalogError {
        return catalogError.message
    }
    return error.localizedDescription
}

extension View {
    /// One alert shape for every catalog / clone failure in this file.
    func voiceCatalogErrorAlert(_ message: Binding<String?>) -> some View {
        alert(AppLocalized("Error", comment: "Title of the voice vendor error alert"),
              isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
              )) {
            Button(AppLocalized("OK", comment: "Dismiss button of the voice vendor error alert")) {
                message.wrappedValue = nil
            }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// Shown wherever a request needs a key the instance does not have yet.
struct VoiceVendorNoKeyRows: View {
    let instanceId: String

    var body: some View {
        Label {
            Text(AppLocalized("Add an API key for this provider first, then come back here.",
                              comment: "Voice vendor sections: no API key yet"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "key.slash")
                .foregroundStyle(.orange)
        }
        NavigationLink {
            // [batch22-C] Opened from a voice page, so that page does
            // not link back to a fresh voice page (endless nesting).
            ProviderInstanceDetailView(instanceId: instanceId,
                                       openedFromVoiceService: true)
        } label: {
            Label(AppLocalized("Open Provider Settings",
                               comment: "Voice vendor sections: link to the provider detail page to add a key"),
                  systemImage: "gearshape")
        }
    }
}

/// Landing a chosen / cloned voice as a model entry in the Voice Output
/// group — the same entry shape Add Custom Voice saves, plus text in/out.
@MainActor
enum VoiceVendorEntryInstaller {
    static func isInstalled(store: ProviderConfigStore, instanceId: String, voiceId: String) -> Bool {
        let entryId = "\(instanceId)/\(voiceId)"
        guard store.entries(for: instanceId).contains(where: { $0.baseModel.id == voiceId }),
              let groupId = store.voiceOutputGroupId,
              let group = store.group(for: groupId) else { return false }
        return group.memberEntryIds.contains(entryId)
    }

    /// Returns true when the voice was newly added to the group.
    @discardableResult
    static func install(store: ProviderConfigStore, instance: ProviderInstance,
                        voiceId: String, displayName: String) -> Bool {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = LLMModel(
            id: voiceId,
            displayName: name.isEmpty ? voiceId : name,
            provider: instance.label,
            modalityOverride: [.textInput, .textOutput, .audioOutput])
        // False just means the entry already exists; group membership below
        // is still ensured either way.
        store.addEntry(ModelEntry(providerInstanceId: instance.id, model: model, isCustom: true))
        guard let groupId = store.ensureDefaultVoiceOutputGroup(),
              var group = store.group(for: groupId) else { return false }
        let entryId = "\(instance.id)/\(voiceId)"
        guard !group.memberEntryIds.contains(entryId) else { return false }
        group.memberEntryIds.append(entryId)
        store.updateGroup(group, orderReason: "user-add")
        return true
    }
}

/// Unsaved speech-only entry for auditioning a voice that has no official
/// sample: ModelQuickTestSheet synthesizes through the vendor's normal
/// path, exactly as Add Custom Voice previews an unsaved voice id.
func makeVoiceAuditionEntry(instance: ProviderInstance, voiceId: String,
                            displayName: String) -> ModelEntry {
    let model = LLMModel(id: voiceId, displayName: displayName,
                         provider: instance.label,
                         modalityOverride: [.audioOutput])
    return ModelEntry(providerInstanceId: instance.id, model: model, isCustom: true)
}

/// [batch21-B] The voices the user themselves added to an instance —
/// picked from the official library, imported, cloned or typed in by
/// hand — as opposed to the seeded official model/voice entries every
/// template ships with. The Added Voices area shows only these (plus
/// preview); official models live in the model picker / availability
/// test instead. A library pick of a seeded voice installs it into the
/// Voice Output group without making the entry custom, so group
/// membership counts as user-added too.
@MainActor
enum VoiceUserVoices {
    /// - Parameter includeHidden: the Added Voices list passes true so
    ///   a hidden voice stays listed (dimmed) and can be shown again
    ///   [batch22-C]; the model test keeps the default, so a hidden
    ///   voice is never its test voice or a listed test model.
    static func entries(store: ProviderConfigStore, instanceId: String,
                        includeHidden: Bool = false) -> [ModelEntry] {
        let memberIds = store.voiceOutputGroupId
            .flatMap { store.group(for: $0)?.memberEntryIds } ?? []
        let members = Set(memberIds)
        let candidates = store.entries(for: instanceId).filter { entry in
            entry.baseModel.isVoiceOutputCandidate
                && (includeHidden || !entry.isHidden)
                // [batch21-F] The FineVoice placeholder seed is not a
                // user voice; it must not sit in Added Voices.
                && entry.baseModel.id != "finevoice"
                && (entry.isCustom || members.contains(entry.id))
        }
        // [batch21-F] One row per voice id: the same voice can exist as
        // both a custom entry and a seeded group member (or twice as
        // custom after a re-add), which showed it duplicated in Added
        // Voices. Prefer a visible entry over a hidden duplicate, then
        // the custom entry (its delete removes it outright); otherwise
        // keep the first. [batch22-C]
        var byVoiceId: [String: ModelEntry] = [:]
        var order: [String] = []
        for entry in candidates {
            let voiceId = entry.baseModel.id
            if let existing = byVoiceId[voiceId] {
                if existing.isHidden && !entry.isHidden {
                    byVoiceId[voiceId] = entry
                } else if entry.isHidden == existing.isHidden,
                          entry.isCustom && !existing.isCustom {
                    byVoiceId[voiceId] = entry
                }
            } else {
                byVoiceId[voiceId] = entry
                order.append(voiceId)
            }
        }
        return order.compactMap { byVoiceId[$0] }
    }

    /// [batch22-C] Hide/show one added voice in the voice picker —
    /// the eye toggle that used to sit on the provider page's model
    /// list, now on the Added Voices row of every voice interface.
    /// Applies to every entry carrying this voice id on the instance,
    /// so a seeded duplicate cannot keep the voice visible (or keep
    /// it hidden) behind the row's back.
    static func setHidden(store: ProviderConfigStore, entry: ModelEntry,
                          hidden: Bool) {
        for other in store.entries(for: entry.providerInstanceId)
        where other.baseModel.id == entry.baseModel.id
            && other.isHidden != hidden {
            var updated = other
            updated.isHidden = hidden
            store.updateEntry(updated)
        }
    }

    /// Swipe-delete one added voice. Custom entries are removed
    /// outright (which also clears their group membership); a seeded
    /// entry the user had added to Voice Output only leaves the group,
    /// so it can be picked again from the library. [batch22-C] Every
    /// entry with this voice id goes, so a duplicate cannot resurrect
    /// the row the user just deleted.
    static func delete(store: ProviderConfigStore, entry: ModelEntry) {
        let sameVoice = store.entries(for: entry.providerInstanceId)
            .filter { $0.baseModel.id == entry.baseModel.id }
        for custom in sameVoice where custom.isCustom {
            store.removeEntry(custom.id)
        }
        let seededIds = Set(sameVoice.filter { !$0.isCustom }.map(\.id))
        guard !seededIds.isEmpty,
              let groupId = store.voiceOutputGroupId,
              var group = store.group(for: groupId),
              group.memberEntryIds.contains(where: seededIds.contains)
        else { return }
        group.memberEntryIds.removeAll { seededIds.contains($0) }
        store.updateGroup(group, orderReason: "user-remove")
    }
}

/// The app's current language code ("zh", "en", …), following the
/// in-app language setting first — the same resolution the title
/// generator uses.
func voiceAppLanguageCode() -> String {
    let selected = (UserDefaults.standard.string(forKey: "appLanguage") ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let tag = selected.isEmpty
        ? (Bundle.main.preferredLocalizations.first ?? Locale.current.identifier)
        : selected
    return Locale(identifier: tag).languageCode?.lowercased() ?? "en"
}

// MARK: - Voice file picker [batch21-A]

/// Presents the system document picker from UIKit instead of SwiftUI's
/// `.fileImporter`.
///
/// Why: the three voice file entrances (FineVoice/Fish voice-pack import,
/// MiMo clone sample, Fish clone audio) live on a `Section`/`Group` inside
/// a `List`, stacked with `.alert` / `.confirmationDialog` on the same
/// view. On iOS 15 a List section has no stable presentation host (the
/// Shadow page already documents this for `.sheet`: "a .sheet on a Section
/// inside a List has no stable host"), and multiple presentation modifiers
/// on one view conflict — tapping "Import Voice File" simply never opened
/// Files. `fileImporter` itself is native on iOS 15 and there is no
/// LegacyIOSCompat shim swallowing it; the host is the problem, so the
/// picker is presented from the topmost view controller, outside SwiftUI
/// presentation entirely. `asCopy: true` hands back a sandbox copy, so
/// callers never depend on security-scoped access outliving the picker.
/// Cancellation reports `CocoaError.userCancelled`, matching what the
/// existing handlers already check for.
enum VoiceFilePicker {
    private final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var completion: ((Result<URL, Error>) -> Void)?
        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            let completion = self.completion
            self.completion = nil
            if let url = urls.first {
                completion?(.success(url))
            } else {
                completion?(.failure(CocoaError(.userCancelled)))
            }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            let completion = self.completion
            self.completion = nil
            completion?(.failure(CocoaError(.userCancelled)))
        }
    }

    /// Retained for the picker's lifetime; replaced on each presentation.
    private static var activeCoordinator: Coordinator?

    static func present(types: [UTType],
                        completion: @escaping (Result<URL, Error>) -> Void) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let top, !(top is UIDocumentPickerViewController) else { return }
        let coordinator = Coordinator()
        coordinator.completion = completion
        activeCoordinator = coordinator
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types,
                                                    asCopy: true)
        picker.delegate = coordinator
        picker.allowsMultipleSelection = false
        top.present(picker, animated: true)
    }
}

// MARK: - Voice library / clone entry points

struct VoiceVendorLibrarySection: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind

    @ObservedObject private var packStore = ImportedVoicePackStore.shared
    @State private var importMessage: String?
    @State private var errorMessage: String?
    @State private var packToDelete: ImportedVoicePack?

    /// Only this vendor's packs; packs imported for the other vendor are
    /// stored too and appear on that provider's page. Imported packs exist
    /// for Fish / FineVoice only.
    private var packs: [ImportedVoicePack] {
        guard let importedVendor = vendor.importedVendor else { return [] }
        return packStore.packs(for: importedVendor)
    }

    private var footerText: String {
        if vendor.importedVendor != nil {
            return AppLocalized("Browse and preview voices, then add one to Voice Output. Imported \(vendor.displayName) groups appear here; groups for the other service are saved and appear on its provider page.",
                                comment: "Voice library footer; the interpolated name is Fish Audio or FineVoice")
        }
        if vendor == .deepgram {
            return AppLocalized("Deepgram's voice is its model. Refresh loads every Aura and Flux voice-model on your account; preview one, then add it to Voice Output.",
                                comment: "Deepgram voice library footer")
        }
        if vendor == .xunfei {
            return AppLocalized("Browse the built-in iFlytek speakers, preview one, then add it to Voice Output. A speaker must be enabled for your app in the iFlytek console first.",
                                comment: "iFlytek voice library footer")
        }
        if vendor.staticVoices != nil {
            return AppLocalized("Browse the built-in \(vendor.displayName) voices, preview one, then add it to Voice Output.",
                                comment: "Voice library footer for vendors with a built-in voice list; the interpolated name is the vendor")
        }
        return AppLocalized("Browse and preview the voices on your \(vendor.displayName) account, then add one to Voice Output.",
                            comment: "Voice library footer for vendors whose voices load from the account; the interpolated name is the vendor")
    }

    var body: some View {
        Section {
            NavigationLink {
                // [batch21-A] Stable identity: the parent page re-renders on
                // every ProviderConfigStore publish, and on iOS 15 a
                // recreated NavigationLink destination can reset the
                // catalog's @State (items, scroll position) mid-browse.
                VoiceCatalogListView(instanceId: instanceId, vendor: vendor)
                    .id("voice-catalog-\(instanceId)-\(String(describing: vendor))")
            } label: {
                Label(AppLocalized("Official Voice Library",
                                   comment: "Link to the vendor voice catalog"),
                      systemImage: "person.wave.2")
            }
            if vendor.importedVendor != nil {
                Button {
                    VoiceFilePicker.present(types: [.json]) { result in
                        handleImport(result)
                    }
                } label: {
                    Label(AppLocalized("Import Voice File",
                                       comment: "Button to import a voice pack JSON file"),
                          systemImage: "tray.and.arrow.down")
                }
            }
            ForEach(packs) { pack in
                NavigationLink {
                    ImportedVoicePackView(instanceId: instanceId, vendor: vendor, pack: pack)
                } label: {
                    importedPackRow(pack)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        packToDelete = pack
                    } label: {
                        Label(AppLocalized("Delete",
                                           comment: "Delete an imported voice group (swipe action)"),
                              systemImage: "trash")
                    }
                }
            }
        } header: {
            Text(AppLocalized("Voice Library",
                              comment: "Voice library section header: official catalog, import, imported groups"))
        } footer: {
            Text(footerText)
        }
        .onAppear {
            packStore.loadIfNeeded()
        }
        .alert(AppLocalized("Import Voice File",
                            comment: "Title of the voice pack import result alert"),
               isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
               )) {
            Button(AppLocalized("OK", comment: "Dismiss button of the voice pack import result alert")) {
                importMessage = nil
            }
        } message: {
            Text(importMessage ?? "")
        }
        .confirmationDialog(
            AppLocalized("Delete this imported group?",
                         comment: "Title of the imported voice group delete confirmation"),
            isPresented: Binding(
                get: { packToDelete != nil },
                set: { if !$0 { packToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(AppLocalized("Delete",
                                comment: "Confirm deleting an imported voice group"),
                   role: .destructive) {
                if let packToDelete {
                    deletePack(packToDelete)
                }
                packToDelete = nil
            }
            Button(AppLocalized("Cancel",
                                comment: "Cancel deleting an imported voice group"),
                   role: .cancel) {
                packToDelete = nil
            }
        } message: {
            if let packToDelete {
                Text(AppLocalized("“\(packToDelete.name)” and its \(packToDelete.voices.count) imported voices will be removed. Voices already added to Voice Output stay.",
                                  comment: "Imported voice group delete confirmation message"))
            }
        }
        .voiceCatalogErrorAlert($errorMessage)
    }

    private func importedPackRow(_ pack: ImportedVoicePack) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(pack.name, systemImage: "waveform")
                    .lineLimit(1)
                Spacer()
                Text(AppLocalized("\(pack.voices.count) voices",
                                  comment: "Imported voice group row: number of voices in the group"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !pack.desc.isEmpty {
                Text(pack.desc)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Import / delete

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            // Cancelling the picker is not an error worth an alert.
            if (error as NSError).code != CocoaError.userCancelled.rawValue {
                errorMessage = voiceCatalogErrorMessage(error)
            }
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = AppLocalized("Could not read the selected file.",
                                            comment: "Voice pack import error: file unreadable")
                return
            }
            do {
                let parsed = try ImportedVoicePackParser.parse(data)
                let summary = try packStore.importPacks(parsed.packs)
                importMessage = importSummaryText(parsed: parsed, summary: summary)
            } catch let error as ImportedVoicePackImportError {
                errorMessage = error.message
            } catch {
                errorMessage = voiceCatalogErrorMessage(error)
            }
        }
    }

    private func importSummaryText(parsed: ImportedVoicePackParseResult,
                                   summary: ImportedVoicePackMergeSummary) -> String {
        var lines = [AppLocalized(
            "Imported \(summary.groups) group(s) with \(summary.voicesAdded) new voice(s).",
            comment: "Voice pack import result: groups and new voices imported")]
        if summary.voicesAlreadyPresent > 0 {
            lines.append(AppLocalized(
                "\(summary.voicesAlreadyPresent) voice(s) were already imported.",
                comment: "Voice pack import result: voices already present"))
        }
        if parsed.skippedGroups > 0 || parsed.skippedVoices > 0 {
            lines.append(AppLocalized(
                "Skipped \(parsed.skippedGroups) group(s) and \(parsed.skippedVoices) voice(s) that were missing a type, a voice list or a vid.",
                comment: "Voice pack import result: skipped groups and voices"))
        }
        let otherPacks = parsed.packs.filter { $0.vendor != vendor.importedVendor }
        if let otherVendor = otherPacks.first?.vendor {
            lines.append(AppLocalized(
                "\(otherPacks.count) group(s) are for \(otherVendor.displayName) and will appear on that provider's page.",
                comment: "Voice pack import result: groups saved for the other vendor; the interpolated name is Fish Audio or FineVoice"))
        }
        return lines.joined(separator: "\n")
    }

    private func deletePack(_ pack: ImportedVoicePack) {
        do {
            try packStore.delete(packId: pack.id)
        } catch let error as ImportedVoicePackImportError {
            errorMessage = error.message
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }
}

// MARK: - Imported voice group

/// Browses one imported group. Groups can hold thousands of voices, so
/// this is a plain lazy List and the search filter is cached in state
/// instead of recomputed on every render.
struct ImportedVoicePackView: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind
    let pack: ImportedVoicePack

    @ObservedObject private var store = ProviderConfigStore.shared
    @ObservedObject private var packStore = ImportedVoicePackStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var visibleVoices: [ImportedVoice]
    @State private var installedVoiceIds: Set<String> = []
    @State private var auditionEntry: ModelEntry?
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    init(instanceId: String, vendor: VoiceServiceVendorKind, pack: ImportedVoicePack) {
        self.instanceId = instanceId
        self.vendor = vendor
        self.pack = pack
        _visibleVoices = State(initialValue: pack.voices)
    }

    private var instance: ProviderInstance? { store.instance(for: instanceId) }

    var body: some View {
        List {
            if !pack.desc.isEmpty || packURL != nil {
                Section {
                    if !pack.desc.isEmpty {
                        Text(pack.desc)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let packURL {
                        Link(destination: packURL) {
                            Label(packURL.host ?? pack.url, systemImage: "link")
                                .font(.footnote)
                                .lineLimit(1)
                        }
                    }
                }
            }
            Section {
                if visibleVoices.isEmpty {
                    Text(AppLocalized("No voices found.",
                                      comment: "Imported voice group empty search state"))
                        .foregroundStyle(.secondary)
                }
                ForEach(visibleVoices) { voice in
                    ImportedVoiceRow(
                        voice: voice,
                        isInstalled: installedVoiceIds.contains(voice.vid),
                        onPreview: { preview(voice) },
                        onUse: { use(voice) })
                }
            } header: {
                Text(AppLocalized("\(visibleVoices.count) voices",
                                  comment: "Imported voice group header: voices shown after filtering"))
            }
        }
        .navigationTitle(pack.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText,
                    prompt: AppLocalized("Search name or description, e.g. gentle female voice",
                                         comment: "Imported voice group search field placeholder"))
        .onChange(of: searchText) { _ in
            refilter()
        }
        .toolbar {
            ToolbarItem(placement: .minisTopBarTrailing) {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel(Text(AppLocalized(
                    "Delete Group",
                    comment: "Imported voice group delete toolbar button")))
            }
        }
        .onAppear {
            refreshInstalled()
        }
        .sheet(item: $auditionEntry) { entry in
            ModelQuickTestSheet(entry: entry)
                .id(entry.id)
                .minisPresentationDetents([.medium, .large])
        }
        .confirmationDialog(
            AppLocalized("Delete this imported group?",
                         comment: "Title of the imported voice group delete confirmation"),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(AppLocalized("Delete",
                                comment: "Confirm deleting an imported voice group"),
                   role: .destructive) {
                deletePack()
            }
            Button(AppLocalized("Cancel",
                                comment: "Cancel deleting an imported voice group"),
                   role: .cancel) {}
        } message: {
            Text(AppLocalized("“\(pack.name)” and its \(pack.voices.count) imported voices will be removed. Voices already added to Voice Output stay.",
                              comment: "Imported voice group delete confirmation message"))
        }
        .voiceCatalogErrorAlert($errorMessage)
    }

    private var packURL: URL? {
        guard let url = URL(string: pack.url),
              url.scheme == "http" || url.scheme == "https",
              url.host != nil else { return nil }
        return url
    }

    private func refilter() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            visibleVoices = pack.voices
            return
        }
        // [batch24] Same all-fields + synonym matching as the
        // official library (女 / 温柔 match Female / Warm).
        visibleVoices = pack.voices.filter {
            VoiceVendorCatalog.catalogItemMatches(
                VoiceCatalogItem(id: $0.vid, title: $0.name,
                                 description: $0.desc, language: "",
                                 sampleURL: nil),
                query: query, appLanguage: voiceAppLanguageCode())
        }
    }

    /// One pass over the instance's entries + group members, so rows do
    /// not each rescan them (the catalog page's per-row check is fine at
    /// page size, not at thousands of rows).
    private func refreshInstalled() {
        guard let groupId = store.voiceOutputGroupId,
              let group = store.group(for: groupId) else {
            installedVoiceIds = []
            return
        }
        let entryVoiceIds = Set(store.entries(for: instanceId).map(\.baseModel.id))
        let prefix = "\(instanceId)/"
        let memberVoiceIds = Set(group.memberEntryIds.compactMap { entryId -> String? in
            entryId.hasPrefix(prefix) ? String(entryId.dropFirst(prefix.count)) : nil
        })
        installedVoiceIds = entryVoiceIds.intersection(memberVoiceIds)
    }

    private func preview(_ voice: ImportedVoice) {
        // Imported voices have no sample URL: synthesize one through the
        // vendor's normal path with an unsaved speech-only entry.
        guard let instance else { return }
        auditionEntry = makeVoiceAuditionEntry(
            instance: instance, voiceId: voice.vid, displayName: voice.name)
    }

    private func use(_ voice: ImportedVoice) {
        guard let instance else { return }
        let added = VoiceVendorEntryInstaller.install(
            store: store, instance: instance, voiceId: voice.vid, displayName: voice.name)
        refreshInstalled()
        MinisToast.show(added
            ? AppLocalized("Added to Voice Output",
                           comment: "Toast after adding an imported voice to the Voice Output group")
            : AppLocalized("Already in Voice Output",
                           comment: "Toast when an imported voice is already in the Voice Output group"))
    }

    private func deletePack() {
        do {
            try packStore.delete(packId: pack.id)
            dismiss()
        } catch let error as ImportedVoicePackImportError {
            errorMessage = error.message
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }
}

private struct ImportedVoiceRow: View {
    let voice: ImportedVoice
    let isInstalled: Bool
    let onPreview: () -> Void
    let onUse: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            cover
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(voice.name)
                        .font(.body.weight(.medium))
                        .lineLimit(2)
                    Spacer()
                    if isInstalled {
                        Label(AppLocalized("Added", comment: "Imported voice row: already in Voice Output"),
                              systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
                if !voice.desc.isEmpty {
                    Text(voice.desc)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                Text(voice.vid)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 16) {
                    Button(action: onPreview) {
                        Label(AppLocalized("Preview", comment: "Imported voice preview button"),
                              systemImage: "play.circle")
                    }
                    .buttonStyle(.borderless)
                    Button(action: onUse) {
                        Label(AppLocalized("Use This Voice", comment: "Imported voice use button"),
                              systemImage: "plus.circle")
                    }
                    .buttonStyle(.borderless)
                    .disabled(isInstalled)
                    Spacer()
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var cover: some View {
        if let coverURL {
            AsyncImage(url: coverURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    coverPlaceholder
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            coverPlaceholder
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var coverPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            Image(systemName: "person.wave.2")
                .foregroundStyle(.secondary)
        }
    }

    private var coverURL: URL? {
        guard let url = URL(string: voice.img),
              url.scheme == "http" || url.scheme == "https",
              url.host != nil else { return nil }
        return url
    }
}

struct VoiceVendorCloneSection: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind

    var body: some View {
        // Fish / FineVoice only; MiMo's clone sample lives in its parameters.
        if vendor == .fishAudio || vendor == .fineVoice {
            Section {
                NavigationLink {
                    VoiceCloneView(instanceId: instanceId, vendor: vendor)
                } label: {
                    Label(AppLocalized("Clone a Voice",
                                       comment: "Link to the voice cloning form"),
                          systemImage: "waveform.badge.plus")
                }
            } footer: {
                Text(footerText)
            }
        }
    }

    private var footerText: String {
        switch vendor {
        case .fishAudio:
            return AppLocalized("Clone a voice from a short local audio file.",
                                comment: "Fish Audio clone link footer")
        case .fineVoice:
            return AppLocalized("Clone a voice from an audio file at a public URL.",
                                comment: "FineVoice clone link footer")
        default:
            return ""
        }
    }
}

// MARK: - Synthesis parameters

struct VoiceVendorParametersSection: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind

    /// Loaded once on appear, not in init: the parent list re-creates this
    /// struct on every render, and load may read from disk.
    @State private var settings: VoiceVendorSettings?

    var body: some View {
        Section {
            if let settings {
                VoiceVendorParametersForm(
                    instanceId: instanceId, vendor: vendor,
                    settings: Binding(get: { settings }, set: { self.settings = $0 }))
            } else {
                ProgressView().controlSize(.small)
            }
        } header: {
            Text(AppLocalized("Speech Parameters",
                              comment: "Voice vendor parameters section header"))
        } footer: {
            Text(footerText)
        }
        .onAppear {
            if settings == nil {
                settings = VoiceVendorSettings.load(instanceId: instanceId)
            }
        }
    }

    private var footerText: String {
        switch vendor {
        case .fishAudio:
            return AppLocalized("Applied to every Fish Audio voice on this provider. Speed here multiplies with the playback speed in the player.",
                                comment: "Fish Audio parameters footer")
        case .fineVoice:
            return AppLocalized("Emotion tags can also be written into the text itself, for example [happy] or [whispering]. The official FineVoice API takes only a voice and the text, so there is no speed or pitch setting here; speed is controlled by the playback speed in the player.",
                                comment: "FineVoice parameters footer; keep [happy] and [whispering] as is")
        case .openAI:
            return AppLocalized("Applied to every voice on this provider. Instructions only take effect with gpt-4o-mini-tts.",
                                comment: "OpenAI parameters footer; keep gpt-4o-mini-tts as is")
        case .elevenLabs:
            return AppLocalized("Applied to every ElevenLabs voice on this provider.",
                                comment: "ElevenLabs parameters footer")
        case .azure:
            return AppLocalized("Applied to every Azure voice on this provider. Speed here multiplies with the playback speed in the player.",
                                comment: "Azure parameters footer")
        case .minimax:
            return AppLocalized("Applied to every MiniMax voice on this provider.",
                                comment: "MiniMax parameters footer")
        case .doubao:
            return AppLocalized("Applied to every Doubao voice on this provider. 0 is the original speed and volume; 100 is about double, -50 about half.",
                                comment: "Doubao parameters footer")
        case .mimo:
            return AppLocalized("The style instruction applies to preset voices. The voice-design description and clone sample apply when the matching MiMo model is selected for voice output.",
                                comment: "MiMo parameters footer")
        case .alibaba:
            return AppLocalized("Voices come from the library above. A cloned voice is read with the model it was created for.",
                                comment: "Alibaba Bailian parameters footer")
        case .deepgram:
            return AppLocalized("Deepgram's voice is its model: pick one in the library above (Aura on /v1/speak, Flux on /v2/speak). Speed here multiplies with the playback speed in the player; expressivity applies to Flux voices only.",
                                comment: "Deepgram parameters footer; keep /v1/speak and /v2/speak as is")
        case .xunfei:
            return AppLocalized("Speed, volume and pitch are iFlytek's 0-100 scales; 50 is normal. A speaker must also be enabled for your app in the iFlytek console, or synthesis fails with 11200 — previewing it in the library is the test.",
                                comment: "iFlytek parameters footer; keep 11200 as is")
        }
    }
}

private struct VoiceVendorParametersForm: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind
    @Binding var settings: VoiceVendorSettings

    @State private var errorMessage: String?
    @State private var textSaveTask: Task<Void, Never>?

    var body: some View {
        Group {
            switch vendor {
            case .fishAudio: fishRows
            case .fineVoice: fineRows
            case .openAI: openAIRows
            case .elevenLabs: elevenRows
            case .azure: azureRows
            case .minimax: minimaxRows
            case .doubao: doubaoRows
            case .mimo: mimoRows
            case .alibaba: alibabaRows
            case .deepgram: deepgramRows
            case .xunfei: xunfeiRows
            }
        }
        .voiceCatalogErrorAlert($errorMessage)
        .onDisappear {
            // Flush a debounced text edit instead of losing it.
            if textSaveTask != nil {
                textSaveTask?.cancel()
                textSaveTask = nil
                settings.save(instanceId: instanceId)
            }
        }
    }

    // MARK: Fish rows

    @ViewBuilder
    private var fishRows: some View {
        // No engine-model list endpoint (GET /model lists voices): the
        // fixed official list plus manual entry.
        VoiceModelPickerRow(instanceId: instanceId, vendor: vendor,
                            settings: $settings,
                            model: binding(\.fishModel),
                            fixed: VoiceVendorSettings.fishModels,
                            autoLabel: nil, online: false)
        VoiceParameterSliderRow(
            title: AppLocalized("Speed", comment: "Fish Audio speed slider label"),
            value: binding(\.fishSpeed), range: 0.5...2.0, step: 0.05,
            format: { String(format: "%.2f×", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Volume", comment: "Fish Audio volume slider label"),
            value: binding(\.fishVolume), range: -20...20, step: 1,
            format: { String(format: "%+.0f dB", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Temperature", comment: "Fish Audio temperature slider label"),
            value: binding(\.fishTemperature), range: 0...1, step: 0.05,
            format: { String(format: "%.2f", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Top P", comment: "Fish Audio top_p slider label"),
            value: binding(\.fishTopP), range: 0...1, step: 0.05,
            format: { String(format: "%.2f", $0) })
        Stepper(value: binding(\.fishChunkLength), in: 100...300, step: 10) {
            MinisLabeledContent {
                Text("\(settings.fishChunkLength)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Text(AppLocalized("Chunk Length", comment: "Fish Audio chunk_length stepper label"))
            }
        }
        Toggle(AppLocalized("Normalize Text", comment: "Fish Audio normalize toggle label"),
               isOn: binding(\.fishNormalize))
        Picker(AppLocalized("Latency", comment: "Fish Audio latency picker label"),
               selection: binding(\.fishLatency)) {
            Text(AppLocalized("Normal", comment: "Fish Audio latency option")).tag("normal")
            Text(AppLocalized("Balanced", comment: "Fish Audio latency option")).tag("balanced")
            Text(AppLocalized("Low", comment: "Fish Audio latency option")).tag("low")
            if !["normal", "balanced", "low"].contains(settings.fishLatency) {
                Text(settings.fishLatency).tag(settings.fishLatency)
            }
        }
    }

    // MARK: FineVoice rows

    @ViewBuilder
    private var fineRows: some View {
        Picker(AppLocalized("Default Emotion", comment: "FineVoice default emotion picker label"),
               selection: binding(\.fineVoiceEmotion)) {
            Text(AppLocalized("None", comment: "FineVoice emotion option: no default emotion")).tag("")
            // Labels name the emotion and show the exact tag sent in the
            // text; the tag values are what gets stored and synthesized.
            Text(AppLocalized("Happy [happy]", comment: "FineVoice emotion option; keep [happy] as is")).tag("happy")
            Text(AppLocalized("Sad [sad]", comment: "FineVoice emotion option; keep [sad] as is")).tag("sad")
            Text(AppLocalized("Breathe [breathe]", comment: "FineVoice emotion option; keep [breathe] as is")).tag("breathe")
            Text(AppLocalized("Whispering [whispering]", comment: "FineVoice emotion option; keep [whispering] as is")).tag("whispering")
            Text(AppLocalized("Excited [excited]", comment: "FineVoice emotion option; keep [excited] as is")).tag("excited")
            if !["", "happy", "sad", "breathe", "whispering", "excited"].contains(settings.fineVoiceEmotion) {
                Text(settings.fineVoiceEmotion).tag(settings.fineVoiceEmotion)
            }
        }
    }

    // MARK: OpenAI rows

    @ViewBuilder
    private var openAIRows: some View {
        VoiceModelPickerRow(instanceId: instanceId, vendor: vendor,
                            settings: $settings,
                            model: binding(\.openAIModel),
                            fixed: VoiceVendorSettings.openAIModels,
                            autoLabel: nil, online: true)
        VoiceParameterTextRow(
            title: AppLocalized("Instructions",
                                comment: "OpenAI TTS instructions field label"),
            placeholder: AppLocalized("For example: speak warmly and slowly.",
                                      comment: "OpenAI TTS instructions field placeholder"),
            text: textBinding(\.openAIInstructions))
    }

    // MARK: ElevenLabs rows

    @ViewBuilder
    private var elevenRows: some View {
        VoiceModelPickerRow(instanceId: instanceId, vendor: vendor,
                            settings: $settings,
                            model: binding(\.elevenModel),
                            fixed: VoiceVendorSettings.elevenModels,
                            autoLabel: nil, online: true)
        VoiceParameterSliderRow(
            title: AppLocalized("Speed", comment: "ElevenLabs speed slider label"),
            value: binding(\.elevenSpeed), range: 0.7...1.2, step: 0.05,
            format: { String(format: "%.2f×", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Stability", comment: "ElevenLabs stability slider label"),
            value: binding(\.elevenStability), range: 0...1, step: 0.05,
            format: { String(format: "%.2f", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Similarity", comment: "ElevenLabs similarity_boost slider label"),
            value: binding(\.elevenSimilarity), range: 0...1, step: 0.05,
            format: { String(format: "%.2f", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Style", comment: "ElevenLabs style slider label"),
            value: binding(\.elevenStyle), range: 0...1, step: 0.05,
            format: { String(format: "%.2f", $0) })
        Toggle(AppLocalized("Speaker Boost", comment: "ElevenLabs use_speaker_boost toggle label"),
               isOn: binding(\.elevenSpeakerBoost))
        Text(AppLocalized("Style and speed apply to v2/v3 models; newer models ignore them and take emotion from audio tags in the text.",
                          comment: "ElevenLabs style and speed model note"))
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    // MARK: Azure rows

    @ViewBuilder
    private var azureRows: some View {
        // Azure has no model choice: the voice (library above, refreshed
        // from the region) is the selection.
        VoiceParameterSliderRow(
            title: AppLocalized("Speed", comment: "Azure speech rate slider label"),
            value: binding(\.azureRate), range: 0.5...2.0, step: 0.05,
            format: { String(format: "%.2f×", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Pitch", comment: "Azure pitch slider label"),
            value: binding(\.azurePitch), range: -12...12, step: 0.5,
            format: { String(format: "%+.1f st", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Volume", comment: "Azure volume slider label"),
            value: binding(\.azureVolume), range: -50...50, step: 5,
            format: { String(format: "%+.0f%%", $0) })
        Picker(AppLocalized("Speaking Style", comment: "Azure speaking style picker label"),
               selection: binding(\.azureStyle)) {
            Text(AppLocalized("None", comment: "Azure style option: no style")).tag("")
            ForEach(VoiceVendorSettings.azureStyles.dropFirst(), id: \.self) { style in
                Text(style).tag(style)
            }
            if !VoiceVendorSettings.azureStyles.contains(settings.azureStyle) {
                Text(settings.azureStyle).tag(settings.azureStyle)
            }
        }
        Text(AppLocalized("A speaking style only works on voices that support it (the library shows each voice's styles); other voices reject it.",
                          comment: "Azure speaking style support note"))
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    // MARK: MiniMax rows

    @ViewBuilder
    private var minimaxRows: some View {
        // No speech-model list endpoint: fixed official list + manual.
        VoiceModelPickerRow(instanceId: instanceId, vendor: vendor,
                            settings: $settings,
                            model: binding(\.minimaxModel),
                            fixed: VoiceVendorSettings.minimaxModels,
                            autoLabel: AppLocalized("Entry's Model",
                                                    comment: "MiniMax model option: keep each entry's own model"),
                            online: false)
        VoiceParameterSliderRow(
            title: AppLocalized("Speed", comment: "MiniMax speed slider label"),
            value: binding(\.minimaxSpeed), range: 0.5...2.0, step: 0.05,
            format: { String(format: "%.2f×", $0) })
        VoiceParameterSliderRow(
            title: AppLocalized("Volume", comment: "MiniMax vol slider label"),
            value: binding(\.minimaxVol), range: 0.1...2.0, step: 0.1,
            format: { String(format: "%.1f×", $0) })
        Picker(AppLocalized("Emotion", comment: "MiniMax emotion picker label"),
               selection: binding(\.minimaxEmotion)) {
            Text(AppLocalized("Default", comment: "MiniMax emotion option: vendor default")).tag("")
            ForEach(VoiceVendorSettings.minimaxEmotions.dropFirst(), id: \.self) { emotion in
                Text(emotion).tag(emotion)
            }
            if !VoiceVendorSettings.minimaxEmotions.contains(settings.minimaxEmotion) {
                Text(settings.minimaxEmotion).tag(settings.minimaxEmotion)
            }
        }
        Stepper(value: binding(\.minimaxPitch), in: -12...12, step: 1) {
            MinisLabeledContent {
                Text(String(format: "%+d", settings.minimaxPitch))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Text(AppLocalized("Pitch", comment: "MiniMax pitch stepper label"))
            }
        }
    }

    // MARK: Doubao rows

    @ViewBuilder
    private var doubaoRows: some View {
        // No model list endpoint: the resource id is the model version.
        VoiceModelPickerRow(instanceId: instanceId, vendor: vendor,
                            settings: $settings,
                            model: binding(\.doubaoModel),
                            fixed: VoiceVendorSettings.doubaoModels,
                            autoLabel: AppLocalized("Match Voice",
                                                    comment: "Doubao model option: the resource matching the speaker"),
                            online: false)
        Stepper(value: binding(\.doubaoSpeechRate), in: -50...100, step: 5) {
            MinisLabeledContent {
                Text(String(format: "%+d", settings.doubaoSpeechRate))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Text(AppLocalized("Speech Rate", comment: "Doubao speech_rate stepper label"))
            }
        }
        Stepper(value: binding(\.doubaoLoudnessRate), in: -50...100, step: 5) {
            MinisLabeledContent {
                Text(String(format: "%+d", settings.doubaoLoudnessRate))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Text(AppLocalized("Loudness", comment: "Doubao loudness_rate stepper label"))
            }
        }
        Picker(AppLocalized("Emotion", comment: "Doubao emotion picker label"),
               selection: binding(\.doubaoEmotion)) {
            Text(AppLocalized("None", comment: "Doubao emotion option: no emotion")).tag("")
            ForEach(VoiceVendorSettings.doubaoEmotions.dropFirst(), id: \.self) { emotion in
                Text(emotion).tag(emotion)
            }
            if !VoiceVendorSettings.doubaoEmotions.contains(settings.doubaoEmotion) {
                Text(settings.doubaoEmotion).tag(settings.doubaoEmotion)
            }
        }
        if !settings.doubaoEmotion.isEmpty {
            Stepper(value: binding(\.doubaoEmotionScale), in: 1...5, step: 1) {
                MinisLabeledContent {
                    Text("\(settings.doubaoEmotionScale)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } label: {
                    Text(AppLocalized("Emotion Strength",
                                      comment: "Doubao emotion_scale stepper label"))
                }
            }
        }
        Text(AppLocalized("Emotion only takes effect on multi-emotion speakers; other speakers ignore or reject it.",
                          comment: "Doubao emotion support note"))
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    // MARK: MiMo rows

    @ViewBuilder
    private var mimoRows: some View {
        VoiceModelPickerRow(instanceId: instanceId, vendor: vendor,
                            settings: $settings,
                            model: binding(\.mimoModel),
                            fixed: VoiceVendorSettings.mimoModels,
                            autoLabel: AppLocalized("Match Entry",
                                                    comment: "MiMo model option: match the selected entry"),
                            online: true)
        VoiceParameterTextRow(
            title: AppLocalized("Style Instruction",
                                comment: "MiMo style instruction field label"),
            placeholder: AppLocalized("For example: cheerful, a little faster.",
                                      comment: "MiMo style instruction field placeholder"),
            text: textBinding(\.mimoStyleInstruction))
        VoiceParameterTextRow(
            title: AppLocalized("Voice Design",
                                comment: "MiMo voice-design description field label"),
            placeholder: AppLocalized("Describe the voice to design.",
                                      comment: "MiMo voice-design description field placeholder"),
            text: textBinding(\.mimoVoiceDesign))
        mimoCloneSampleRows
    }

    @ViewBuilder
    private var mimoCloneSampleRows: some View {
        MinisLabeledContent {
            Text(cloneSampleSummary)
                .foregroundStyle(.secondary)
        } label: {
            Text(AppLocalized("Clone Sample",
                              comment: "MiMo voice-clone sample row label"))
        }
        Button {
            VoiceFilePicker.present(types: Self.cloneSampleTypes) { result in
                handleCloneSamplePick(result)
            }
        } label: {
            Label(AppLocalized("Choose Audio File",
                               comment: "MiMo clone sample file picker button"),
                  systemImage: "doc.badge.plus")
        }
        if !settings.mimoCloneSampleBase64.isEmpty {
            Button(role: .destructive) {
                settings.mimoCloneSampleBase64 = ""
                settings.save(instanceId: instanceId)
            } label: {
                Label(AppLocalized("Remove Clone Sample",
                                   comment: "MiMo clone sample remove button"),
                      systemImage: "trash")
            }
        }
        Text(AppLocalized("A short WAV or MP3 clip of the voice to clone, up to 10 MB. It is stored on this device and sent with each clone synthesis, so a few seconds of clear speech is best.",
                          comment: "MiMo clone sample size and storage note"))
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private var cloneSampleSummary: String {
        let base64 = settings.mimoCloneSampleBase64
        guard !base64.isEmpty else {
            return AppLocalized("None", comment: "MiMo clone sample summary: no sample chosen")
        }
        // Decoded size from the base64 length, without decoding megabytes
        // on every render.
        let padding = base64.hasSuffix("==") ? 2 : (base64.hasSuffix("=") ? 1 : 0)
        let bytes = base64.count / 4 * 3 - padding
        return ByteCountFormatter.string(fromByteCount: Int64(max(bytes, 0)),
                                         countStyle: .file)
    }

    private static var cloneSampleTypes: [UTType] {
        [.wav, .mp3]
    }

    private func handleCloneSamplePick(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            if (error as NSError).code != CocoaError.userCancelled.rawValue {
                errorMessage = voiceCatalogErrorMessage(error)
            }
        case .success(let url):
            let ext = url.pathExtension.lowercased()
            guard ["wav", "mp3"].contains(ext) else {
                errorMessage = AppLocalized("Choose a WAV or MP3 file.",
                                            comment: "MiMo clone sample unsupported file type error")
                return
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = AppLocalized("Could not read the selected file.",
                                            comment: "MiMo clone sample error: file unreadable")
                return
            }
            guard data.count <= VoiceVendorSettings.mimoCloneSampleMaxBytes else {
                errorMessage = AppLocalized("That file is larger than 10 MB. Choose a shorter clip.",
                                            comment: "MiMo clone sample too large error")
                return
            }
            settings.mimoCloneSampleBase64 = data.base64EncodedString()
            settings.save(instanceId: instanceId)
        }
    }

    // MARK: Alibaba rows

    @ViewBuilder
    private var alibabaRows: some View {
        VoiceModelPickerRow(instanceId: instanceId, vendor: vendor,
                            settings: $settings,
                            model: binding(\.alibabaModel),
                            fixed: VoiceVendorSettings.alibabaModels,
                            autoLabel: AppLocalized("Match Voice", comment: "Alibaba Bailian model option: the model matching the voice's version"),
                            online: true)
        Text(AppLocalized("System voices are coupled to a model version, so Match Voice reads each library voice with its own model. Pick a model only to override that; a cloned voice is always read with the model it was created for.",
                          comment: "Alibaba Bailian model picker note"))
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    // MARK: Deepgram rows

    @ViewBuilder
    private var deepgramRows: some View {
        VoiceParameterSliderRow(
            title: AppLocalized("Speed", comment: "Deepgram speed slider label"),
            value: binding(\.deepgramSpeed), range: 0.5...1.5, step: 0.05,
            format: { String(format: "%.2f×", $0) })
        Stepper(value: binding(\.deepgramExpressivity), in: -2...2, step: 1) {
            MinisLabeledContent {
                Text(String(format: "%+d", settings.deepgramExpressivity))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Text(AppLocalized("Expressivity (Flux)",
                                  comment: "Deepgram Flux expressivity stepper label"))
            }
        }
    }

    // MARK: iFlytek rows

    @ViewBuilder
    private var xunfeiRows: some View {
        // No model choice: the speaker (vcn) in the library is it.
        xunfeiStepper(title: AppLocalized("Speed", comment: "iFlytek speed stepper label"),
                      value: binding(\.xunfeiSpeed), current: settings.xunfeiSpeed)
        xunfeiStepper(title: AppLocalized("Volume", comment: "iFlytek volume stepper label"),
                      value: binding(\.xunfeiVolume), current: settings.xunfeiVolume)
        xunfeiStepper(title: AppLocalized("Pitch", comment: "iFlytek pitch stepper label"),
                      value: binding(\.xunfeiPitch), current: settings.xunfeiPitch)
    }

    private func xunfeiStepper(title: String, value: Binding<Int>, current: Int) -> some View {
        Stepper(value: value, in: 0...100, step: 5) {
            MinisLabeledContent {
                Text("\(current)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Text(title)
            }
        }
    }

    /// Text edits save debounced: with a MiMo clone sample stored, every
    /// save re-encodes the whole settings blob.
    private func textBinding(_ keyPath: WritableKeyPath<VoiceVendorSettings, String>) -> Binding<String> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: {
                settings[keyPath: keyPath] = $0
                textSaveTask?.cancel()
                textSaveTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    guard !Task.isCancelled else { return }
                    settings.save(instanceId: instanceId)
                }
            })
    }

    /// Every change saves immediately.
    private func binding<T>(_ keyPath: WritableKeyPath<VoiceVendorSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: {
                settings[keyPath: keyPath] = $0
                settings.save(instanceId: instanceId)
            })
    }
}

private struct VoiceParameterSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MinisLabeledContent {
                Text(format(value))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } label: {
                Text(title)
            }
            Slider(value: $value, in: range, step: step)
        }
        .padding(.vertical, 2)
    }
}

/// A labelled multi-line text parameter (instructions, style prompts).
private struct VoiceParameterTextRow: View {
    let title: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                }
                TextEditor(text: $text)
                    .frame(minHeight: 64)
            }
        }
        .padding(.vertical, 2)
    }
}

/// [batch22-C] The display name of a speech model / voice-model id,
/// for the model picker and the availability test: the name leads,
/// the id follows in small type beside it. Sources, in order: the
/// instance's own entries (a user voice's name, a seeded model's
/// name — Fish entries carry a "fish-audio/" prefix the settings
/// model id does not), the vendor's built-in voice table, then the
/// known official model names below. An id with no known name (a
/// manually entered one) is its own name and is not repeated.
enum VoiceModelDisplayName {
    static func name(for id: String, vendor: VoiceServiceVendorKind?,
                     entries: [ModelEntry]) -> String {
        if id.isEmpty { return id }
        if let entry = entries.first(where: {
            $0.baseModel.id == id || $0.baseModel.id.hasSuffix("/\(id)")
        }), entry.model.displayName != entry.baseModel.id,
           entry.model.displayName != id {
            return entry.model.displayName
        }
        if let title = vendor?.staticVoices?.first(where: { $0.id == id })?.title,
           title != id {
            return title
        }
        return knownNames[id] ?? id
    }

    /// Official speech-model names for the built-in default lists
    /// (the vendors publish ids, not names, for these).
    private static let knownNames: [String: String] = [
        // Fish Audio engine models
        "s2.1-pro-free": "Fish S2.1 Pro (Free)",
        "s3-pro-free": "Fish S3 Pro (Free)",
        "s3-pro": "Fish S3 Pro",
        "s2.1-pro": "Fish S2.1 Pro",
        "s2-pro": "Fish S2 Pro",
        "drama-3": "Fish Audio: Drama 3",
        "s1": "Fish S1",
        // OpenAI
        "gpt-4o-mini-tts": "GPT-4o Mini TTS",
        "tts-1": "TTS-1",
        "tts-1-hd": "TTS-1 HD",
        // ElevenLabs
        "eleven_multilingual_v2": "Eleven Multilingual v2",
        "eleven_flash_v2_5": "Eleven Flash v2.5",
        "eleven_turbo_v2_5": "Eleven Turbo v2.5",
        "eleven_v3": "Eleven v3",
        "eleven_flash_v2": "Eleven Flash v2",
        "eleven_turbo_v2": "Eleven Turbo v2",
        // MiniMax
        "speech-2.8-hd": "Speech 2.8 HD",
        "speech-2.8-turbo": "Speech 2.8 Turbo",
        "speech-2.6-hd": "Speech 2.6 HD",
        "speech-2.6-turbo": "Speech 2.6 Turbo",
        "speech-02-hd": "Speech 02 HD",
        "speech-02-turbo": "Speech 02 Turbo",
        "speech-01-hd": "Speech 01 HD",
        "speech-01-turbo": "Speech 01 Turbo",
        // Doubao resource ids
        "seed-tts-2.0": "Seed TTS 2.0",
        "seed-tts-1.0": "Seed TTS 1.0",
        "seed-icl-2.0": "Seed ICL 2.0",
        "seed-icl-1.0": "Seed ICL 1.0",
        // MiMo
        "mimo-v2.5-tts": "MiMo v2.5 TTS",
        "mimo-v2.5-tts-voicedesign": "MiMo v2.5 TTS VoiceDesign",
        "mimo-v2.5-tts-voiceclone": "MiMo v2.5 TTS VoiceClone",
        // Alibaba Bailian
        "cosyvoice-v2": "CosyVoice v2",
        "cosyvoice-v3-flash": "CosyVoice v3 Flash",
        "cosyvoice-v3-plus": "CosyVoice v3 Plus",
        "cosyvoice-v3.5-flash": "CosyVoice v3.5 Flash",
        "cosyvoice-v3.5-plus": "CosyVoice v3.5 Plus",
        // Deepgram voice-models (seeded entries normally name these)
        "aura-asteria-en": "Aura Asteria (TTS, EN F)",
        "aura-luna-en": "Aura Luna (TTS, EN F)",
        "aura-orion-en": "Aura Orion (TTS, EN M)",
    ]
}

/// [batch22-C] Name first, model id in small type beside it — one
/// label shape for the model picker and the availability test.
private struct VoiceModelNameLabel: View {
    let name: String
    let id: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if name != id && !id.isEmpty {
                Text(id)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}

/// Speech-model picker row [batch21-B]: a link into the model list,
/// where models are selectable and swipe-deletable (a manually added
/// model is removed; a built-in / online one is hidden, restorable
/// from the same page), the online list refreshes where the vendor
/// publishes one, and a manual official model id can be added and
/// stays listed. Selecting a model saves it to the instance settings
/// at once, and synthesis reads it from there.
private struct VoiceModelPickerRow: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind
    @Binding var settings: VoiceVendorSettings
    @Binding var model: String
    /// Fixed official ids; may start with "" (the auto option).
    let fixed: [String]
    /// Label for the "" option; nil when there is none.
    let autoLabel: String?
    /// Whether the vendor publishes an online model list.
    let online: Bool
    @ObservedObject private var store = ProviderConfigStore.shared

    var body: some View {
        NavigationLink {
            VoiceModelListView(instanceId: instanceId, vendor: vendor,
                               settings: $settings, model: $model,
                               fixed: fixed, autoLabel: autoLabel, online: online)
        } label: {
            MinisLabeledContent {
                // [batch22-C] Name first, id small beside it.
                VoiceModelNameLabel(
                    name: model.isEmpty
                        ? (autoLabel ?? model)
                        : VoiceModelDisplayName.name(
                            for: model, vendor: vendor,
                            entries: store.entries(for: instanceId)),
                    id: model)
                    .foregroundStyle(.secondary)
            } label: {
                Text(AppLocalized("Model", comment: "Voice vendor speech model picker label"))
            }
        }
    }
}

private struct VoiceModelListView: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind
    @Binding var settings: VoiceVendorSettings
    @Binding var model: String
    let fixed: [String]
    let autoLabel: String?
    let online: Bool

    @ObservedObject private var store = ProviderConfigStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var fetched: [VoiceModelItem] = []
    @State private var isLoading = false
    @State private var manualModel = ""
    @State private var errorMessage: String?

    private var instance: ProviderInstance? { store.instance(for: instanceId) }

    /// Auto option + fixed + fetched + manual + the current value (a
    /// model saved by another build stays selectable), minus the ones
    /// the user swipe-deleted. The current model is never hidden from
    /// its own picker, even if it was deleted while selected elsewhere.
    private var options: [String] {
        var seen = Set<String>()
        var out: [String] = []
        let all = fixed + fetched.map(\.id) + settings.manualModels + [model]
        for id in all where seen.insert(id).inserted {
            if id == model || !settings.hiddenModels.contains(id) {
                out.append(id)
            }
        }
        return out
    }

    /// [batch22-C] The model's name; the id rides beside it in small
    /// type (VoiceModelNameLabel), not in parentheses at full size.
    private func title(for id: String) -> String {
        if id.isEmpty { return autoLabel ?? id }
        if let item = fetched.first(where: { $0.id == id }), item.title != id {
            return item.title
        }
        return VoiceModelDisplayName.name(
            for: id, vendor: vendor, entries: store.entries(for: instanceId))
    }

    private func isManual(_ id: String) -> Bool {
        settings.manualModels.contains(id) && !fixed.contains(id)
    }

    var body: some View {
        List {
            Section {
                ForEach(options, id: \.self) { id in
                    Button {
                        model = id
                        dismiss()
                    } label: {
                        HStack(spacing: 8) {
                            VoiceModelNameLabel(name: title(for: id), id: id)
                                .foregroundStyle(Color(UIColor.label))
                            if isManual(id) {
                                Text(AppLocalized("Manual",
                                                  comment: "Voice model list: manually added model badge"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            if id == model {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !id.isEmpty {
                            Button(role: .destructive) {
                                deleteModel(id)
                            } label: {
                                Label(AppLocalized("Delete",
                                                   comment: "Delete a speech model from the picker (swipe action)"),
                                      systemImage: "trash")
                            }
                        }
                    }
                }
            } footer: {
                Text(AppLocalized("Swipe left to delete a model. Deleted built-in models can be restored below; the availability test still lists the official defaults.",
                                  comment: "Voice model list swipe-delete footer"))
            }
            if online {
                Section {
                    Button {
                        Task { await refresh() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoading {
                                ProgressView().controlSize(.small)
                            }
                            Label(AppLocalized("Refresh Model List",
                                               comment: "Voice vendor online model list refresh button"),
                                  systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(isLoading)
                    if !fetched.isEmpty {
                        Text(AppLocalized("\(fetched.count) speech models loaded from your account. Pick one above to use it for read-aloud.",
                                          comment: "Voice vendor online model list loaded note"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                HStack(spacing: 8) {
                    TextField(AppLocalized("Add an official model ID",
                                           comment: "Voice vendor manual model id field placeholder"),
                              text: $manualModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { addManual() }
                    Button(AppLocalized("Add", comment: "Voice vendor manual model id add button")) {
                        addManual()
                    }
                    .disabled(manualModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text(AppLocalized("Add by ID", comment: "Voice model manual add section header"))
            }
            if !settings.hiddenModels.isEmpty {
                Section {
                    Button {
                        settings.hiddenModels = []
                        settings.save(instanceId: instanceId)
                    } label: {
                        Label(AppLocalized("Restore Deleted Models (\(settings.hiddenModels.count))",
                                           comment: "Voice model list: restore swipe-deleted built-in models"),
                              systemImage: "arrow.uturn.backward")
                    }
                }
            }
        }
        .navigationTitle(AppLocalized("Model", comment: "Voice vendor speech model picker label"))
        .navigationBarTitleDisplayMode(.inline)
        .voiceCatalogErrorAlert($errorMessage)
    }

    private func addManual() {
        let id = manualModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        if !settings.manualModels.contains(id) {
            settings.manualModels.append(id)
        }
        settings.hiddenModels.removeAll { $0 == id }
        settings.save(instanceId: instanceId)
        model = id
        manualModel = ""
        dismiss()
    }

    private func deleteModel(_ id: String) {
        if settings.manualModels.contains(id) {
            settings.manualModels.removeAll { $0 == id }
        }
        if fixed.contains(id) || fetched.contains(where: { $0.id == id }),
           !settings.hiddenModels.contains(id) {
            settings.hiddenModels.append(id)
        }
        settings.save(instanceId: instanceId)
        if model == id {
            // The selected model was deleted: fall back to the first
            // remaining option instead of synthesising with a model the
            // picker no longer shows.
            model = options.first(where: { $0 != id }) ?? ""
        }
    }

    @MainActor
    private func refresh() async {
        guard let credentials = VoiceVendorCredentials.load(instance: instance) else {
            errorMessage = AppLocalized("Add an API key for this provider first, then come back here.",
                                        comment: "Voice vendor sections: no API key yet")
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            switch vendor {
            case .openAI:
                fetched = try await VoiceVendorCatalog.openAIModels(
                    key: credentials.key, baseURL: credentials.baseURL,
                    providerId: credentials.providerId)
            case .elevenLabs:
                fetched = try await VoiceVendorCatalog.elevenModels(
                    key: credentials.key, baseURL: credentials.baseURL,
                    providerId: credentials.providerId)
            case .mimo:
                fetched = try await VoiceVendorCatalog.mimoModels(
                    key: credentials.key, baseURL: credentials.baseURL,
                    providerId: credentials.providerId)
            case .alibaba:
                fetched = try await VoiceVendorCatalog.alibabaModels(
                    key: credentials.key, baseURL: credentials.baseURL,
                    providerId: credentials.providerId)
            default:
                fetched = []
            }
            if fetched.isEmpty {
                errorMessage = AppLocalized("No speech models came back for this account. The built-in list above still works.",
                                            comment: "Voice vendor online model list empty note")
            }
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }
}

// MARK: - Model availability test [batch21-B]

/// "Test Model Availability" entry for the voice service page: the
/// official default models plus the user's manual ones, each tested by
/// synthesizing a short sample (played back on success; the vendor's
/// own failure reason on failure). Shown for every voice interface —
/// for vendors whose voice is the model, the listed ids are the
/// default / manual voice-models themselves.
struct VoiceModelTestSection: View {
    let instanceId: String
    /// Nil for voice vendors without vendor sections (Zhipu, Groq):
    /// their seeded official entries are the default list.
    let vendor: VoiceServiceVendorKind?

    var body: some View {
        Section {
            NavigationLink {
                VoiceModelTestView(instanceId: instanceId, vendor: vendor)
            } label: {
                Label(AppLocalized("Test Model Availability",
                                   comment: "Link to the speech model availability test"),
                      systemImage: "checkmark.shield")
            }
        } footer: {
            Text(AppLocalized("Synthesizes a short sample with each model to check whether your account can use it. A successful test plays the sample; a failure shows the vendor's reason.",
                              comment: "Model availability test section footer"))
        }
    }
}

struct VoiceModelTestView: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind?

    @ObservedObject private var store = ProviderConfigStore.shared
    @State private var settings: VoiceVendorSettings?
    @State private var manualModel = ""
    @State private var testingId: String?
    @State private var results: [String: VoiceModelTestOutcome] = [:]
    @State private var audioPlayer: AVAudioPlayer?

    private var instance: ProviderInstance? { store.instance(for: instanceId) }

    /// Official defaults + manual models + the currently selected
    /// settings model, de-duplicated. Swipe-deleted picker models stay
    /// listed here: testing one is how the user decides to restore it.
    private var models: [String] {
        guard let settings else { return [] }
        var defaults = vendor?.defaultModels ?? []
        if vendor == nil {
            // No vendor sections: the seeded official speech entries are
            // the defaults (user-added voices are not models).
            defaults = store.entries(for: instanceId)
                .filter { $0.baseModel.isVoiceOutputCandidate && !$0.isCustom }
                .map(\.baseModel.id)
        }
        // Voice-is-model vendors: the user's added voices are testable
        // models too (FineVoice has no default list at all).
        if let vendor, !vendor.hasSettingsModel {
            defaults += VoiceUserVoices.entries(store: store, instanceId: instanceId)
                .map(\.baseModel.id)
                .filter { $0 != "finevoice" }
        }
        var seen = Set<String>()
        var out: [String] = []
        let current = vendor?.currentModel(in: settings) ?? ""
        for id in defaults + settings.manualModels + [current]
        where !id.isEmpty && seen.insert(id).inserted {
            out.append(id)
        }
        return out
    }

    private func isManual(_ id: String) -> Bool {
        guard let settings else { return false }
        return settings.manualModels.contains(id)
            && !(vendor?.defaultModels.contains(id) ?? false)
    }

    /// The voice the test synthesizes with, named in the footer so a
    /// failure can be read correctly (a model can reject one voice and
    /// accept another).
    private var testVoiceId: String? {
        if let userVoice = VoiceUserVoices.entries(store: store, instanceId: instanceId)
            .first(where: { $0.baseModel.id != "finevoice" }) {
            return userVoice.baseModel.id
        }
        return vendor?.fallbackTestVoice
    }

    var body: some View {
        List {
            if settings == nil {
                ProgressView().controlSize(.small)
            } else {
                Section {
                    if models.isEmpty {
                        Text(AppLocalized("No default models for this service. Add a model ID below to test it, or add a voice from the library first.",
                                          comment: "Model availability test empty state"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(models, id: \.self) { id in
                        modelRow(id)
                    }
                } header: {
                    Text(AppLocalized("Default & Manual Models",
                                      comment: "Model availability test list header"))
                } footer: {
                    Text(footerText)
                }
                Section {
                    HStack(spacing: 8) {
                        TextField(AppLocalized("Add an official model ID",
                                               comment: "Voice vendor manual model id field placeholder"),
                                  text: $manualModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { addManual() }
                        Button(AppLocalized("Add", comment: "Voice vendor manual model id add button")) {
                            addManual()
                        }
                        .disabled(testingId != nil || manualModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text(AppLocalized("Add by ID", comment: "Voice model manual add section header"))
                } footer: {
                    Text(AppLocalized("Manual models are saved on this provider and also appear in the model picker. Swipe left on one to delete it.",
                                      comment: "Model availability test manual add footer"))
                }
            }
        }
        .navigationTitle(AppLocalized("Test Model Availability",
                                      comment: "Link to the speech model availability test"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if settings == nil {
                settings = VoiceVendorSettings.load(instanceId: instanceId)
            }
        }
        .onDisappear {
            audioPlayer?.stop()
        }
    }

    private var footerText: String {
        if let vendor, !vendor.hasSettingsModel {
            return AppLocalized("For \(vendor.displayName) the voice is the model, so each test synthesizes with that voice-model itself. Tap a model to test it.",
                                comment: "Model availability test footer for voice-is-model vendors; the interpolated name is the vendor")
        }
        if let testVoiceId {
            // [batch22-C] Name the test voice by its display name when
            // it has one, not by a bare voice id.
            let voiceName = VoiceModelDisplayName.name(
                for: testVoiceId, vendor: vendor,
                entries: store.entries(for: instanceId))
            return AppLocalized("Tap a model to test it with the voice “\(voiceName)”. Testing does not change the model selected for read-aloud.",
                                comment: "Model availability test footer naming the test voice")
        }
        return AppLocalized("Tap a model to test it. Testing does not change the model selected for read-aloud.",
                            comment: "Model availability test footer")
    }

    private func modelRow(_ id: String) -> some View {
        Button {
            Task { await test(id) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    // [batch22-C] Name first (a user voice's name where
                    // the voice is the model, the official model name
                    // otherwise), model id in small type beside it.
                    VoiceModelNameLabel(
                        name: VoiceModelDisplayName.name(
                            for: id, vendor: vendor,
                            entries: store.entries(for: instanceId)),
                        id: id)
                        .foregroundStyle(Color(UIColor.label))
                    if isManual(id) {
                        Text(AppLocalized("Manual",
                                          comment: "Voice model list: manually added model badge"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                    if let vendor, let settings,
                       vendor.currentModel(in: settings) == id {
                        Text(AppLocalized("In Use",
                                          comment: "Model availability test: model currently selected for read-aloud"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    if testingId == id {
                        ProgressView().controlSize(.small)
                    } else if let result = results[id] {
                        Image(systemName: result.isSuccess
                              ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(result.isSuccess ? .green : .red)
                    } else {
                        Image(systemName: "play.circle")
                            .foregroundStyle(Color.accentColor)
                    }
                }
                if let result = results[id] {
                    Text(result.message)
                        .font(.footnote)
                        .foregroundStyle(result.isSuccess ? Color.secondary : Color.red)
                        .multilineTextAlignment(.leading)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(testingId != nil)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if isManual(id) {
                Button(role: .destructive) {
                    deleteManual(id)
                } label: {
                    Label(AppLocalized("Delete",
                                       comment: "Delete a speech model from the picker (swipe action)"),
                          systemImage: "trash")
                }
            }
        }
    }

    private func addManual() {
        let id = manualModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, var settings else { return }
        if !settings.manualModels.contains(id) {
            settings.manualModels.append(id)
        }
        settings.hiddenModels.removeAll { $0 == id }
        settings.save(instanceId: instanceId)
        self.settings = settings
        manualModel = ""
    }

    private func deleteManual(_ id: String) {
        guard var settings else { return }
        settings.manualModels.removeAll { $0 == id }
        settings.save(instanceId: instanceId)
        self.settings = settings
        results[id] = nil
    }

    /// One availability test: synthesize a short sample through the
    /// vendor's normal path and play it. For settings-model vendors the
    /// tested model is written to the settings for the duration of the
    /// request (that is where synthesis reads it) and the previous
    /// selection is restored afterwards, success or failure.
    @MainActor
    private func test(_ modelId: String) async {
        guard testingId == nil, let instance, var settings else { return }
        guard let provider = VoiceProviderFactory.make(for: instance),
              provider.supportsVoiceOutput else {
            results[modelId] = .failure(AppLocalized(
                "This service does not support speech synthesis.",
                comment: "Model availability test: no speech output"))
            return
        }
        // What the entry id of the test request is: the test voice for
        // settings-model vendors, the model itself where voice = model.
        let entryId: String
        if let vendor, vendor.hasSettingsModel {
            if let voice = testVoiceId {
                entryId = voice
            } else if vendor == .fishAudio {
                // No added voice yet: a Fish model entry speaks the
                // model's own default voice through the compat layer.
                entryId = modelId.hasPrefix("fish-audio/")
                    ? modelId : "fish-audio/\(modelId)"
            } else {
                results[modelId] = .failure(AppLocalized(
                    "Add a voice from the library first, then test the model with it.",
                    comment: "Model availability test: no voice to test with"))
                return
            }
        } else {
            entryId = modelId
        }

        testingId = modelId
        defer { testingId = nil }
        let original = settings
        if let vendor, vendor.hasSettingsModel {
            vendor.setCurrentModel(modelId, in: &settings)
            settings.save(instanceId: instanceId)
            self.settings = settings
        }
        do {
            let request = VoiceOutputRequest(
                input: AppLocalized("Hi! This is Minis testing text to speech.",
                                    comment: "Model availability test sample text"),
                model: entryId, voice: entryId, speed: nil, responseFormat: .mp3)
            let data = try await provider.synthesize(request)
            guard !data.isEmpty else {
                throw VoiceCatalogError.invalidResponse(
                    vendor: vendor?.displayName ?? instance.label,
                    detail: AppLocalized("no audio was returned",
                                         comment: "Model availability test: empty audio"))
            }
            play(data)
            results[modelId] = .success(AppLocalized(
                "Available — sample played (\(data.count) bytes).",
                comment: "Model availability test success message"))
        } catch {
            results[modelId] = .failure(voiceCatalogErrorMessage(error))
        }
        if let vendor, vendor.hasSettingsModel {
            original.save(instanceId: instanceId)
            self.settings = original
        }
    }

    private func play(_ data: Data) {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio,
                                                         options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        guard let player = try? AVAudioPlayer(data: data) else { return }
        player.prepareToPlay()
        player.play()
        audioPlayer = player  // retain — must outlive playback
    }
}

private enum VoiceModelTestOutcome {
    case success(String)
    case failure(String)

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
    var message: String {
        switch self {
        case .success(let text), .failure(let text): return text
        }
    }
}


// MARK: - Official voice library

struct VoiceCatalogListView: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind

    @ObservedObject private var store = ProviderConfigStore.shared
    @State private var hasKey = false
    @State private var items: [VoiceCatalogItem] = []
    @State private var searchText = ""
    @State private var selfOnly = false
    /// [batch21-B, batch22-A] Every language-filtered library defaults
    /// to the app language's voices first (Fish's original scheme,
    /// now shared); turning it off browses every language. An explicit
    /// language code below overrides it.
    @State private var appLanguageFirst = true
    /// Last library load failure, shown in-page with a retry (the
    /// vendor's own reason, not a bare alert). [batch21-B]
    @State private var loadError: String?
    @State private var languageCode = ""
    @State private var nextPage = 1
    @State private var canLoadMore = false
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var searchTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var auditionEntry: ModelEntry?
    @State private var previewLoadingId: String?
    @State private var playingId: String?
    @State private var audioPlayer: AVAudioPlayer?
    @State private var manualVoiceId = ""
    /// [batch24] FineVoice search is local-only: the server `keyword`
    /// matches names only and returns the UNFILTERED page (not an
    /// empty one) for Chinese queries, so searching 女 / 温柔 showed
    /// the whole library and the old empty-reply fallback never
    /// fired. With a query present the library pages the unfiltered
    /// list (auto-paging on the first load until enough matches) and
    /// `visibleItems` filters over every displayed field. This flag
    /// records that mode; `fineVoiceExhausted` records that paging
    /// reached the end so Load More can hide.
    @State private var fineVoiceLocalSearch = false
    @State private var fineVoiceExhausted = false

    private var instance: ProviderInstance? { store.instance(for: instanceId) }

    /// Fish searches on the server; every other vendor's search box filters
    /// the loaded list locally (FineVoice: the pages loaded so far; Azure:
    /// the full region list; static tables: the whole table).
    /// [batch22-A] The local language scheme also lives here: an
    /// explicit language code filters the loaded list, otherwise
    /// app-language voices sort first. Fish / FineVoice already
    /// applied both on the server, so their pages pass through.
    private var visibleItems: [VoiceCatalogItem] {
        var result = items
        if vendor.supportsLanguageFilter, !vendor.filtersLanguageOnServer {
            let code = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
            if !code.isEmpty {
                result = result.filter {
                    VoiceVendorCatalog.languageMatches($0.language, code: code)
                }
            } else if appLanguageFirst {
                result = VoiceVendorCatalog.appLanguageFirst(
                    result, appLanguage: voiceAppLanguageCode())
            }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        // [batch24] FineVoice ALWAYS filters locally when a query is
        // present (its server keyword is unreliable — see
        // searchesLocally), over every displayed field with
        // cross-language synonyms (女 / 温柔 match Female / Warm).
        let searchesLocally = vendor.searchesLocally || vendor == .fineVoice
        guard searchesLocally, !query.isEmpty else { return result }
        let appLanguage = voiceAppLanguageCode()
        return result.filter {
            VoiceVendorCatalog.catalogItemMatches($0, query: query,
                                                  appLanguage: appLanguage)
        }
    }

    var body: some View {
        // [batch21-A] Constant section structure. The no-key state used to
        // REPLACE the whole list content (one section instead of three),
        // and `hasKey` flips in onAppear — on iOS 15's UITableView-backed
        // List a structural change like that reloads the table and resets
        // the scroll offset to the top, which is the reported "scrolling
        // the official library occasionally jumps back to the top" (any
        // later store publish re-evaluating the branch could do the same).
        // The no-key rows now live inside the results section; the three
        // sections exist in every state.
        List {
            filterSection
            resultsSection
            manualAddSection
        }
        .navigationTitle(AppLocalized("Official Voice Library",
                                      comment: "Voice catalog page title"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: vendor.searchPrompt)
        .onSubmit(of: .search) {
            if !vendor.searchesLocally { Task { await load(reset: true) } }
        }
        .onChange(of: searchText) { _ in
            guard !vendor.searchesLocally, hasKey, hasLoaded else { return }
            searchTask?.cancel()
            searchTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                await load(reset: true)
            }
        }
        .toolbar {
            ToolbarItem(placement: .minisTopBarTrailing) {
                Button {
                    Task { await load(reset: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading || vendor.staticVoices != nil
                          || (vendor.libraryNeedsKey && !hasKey))
                .accessibilityLabel(Text(AppLocalized("Refresh voices",
                                                      comment: "Voice catalog refresh button")))
            }
        }
        .onAppear {
            hasKey = VoiceVendorCredentials.hasKey(instanceId: instanceId)
            if !hasLoaded, vendor.staticVoices != nil || hasKey {
                Task { await load(reset: true) }
            }
        }
        .onDisappear {
            searchTask?.cancel()
            audioPlayer?.stop()
            playingId = nil
        }
        .sheet(item: $auditionEntry) { entry in
            ModelQuickTestSheet(entry: entry)
                .id(entry.id)
                .minisPresentationDetents([.medium, .large])
        }
        .voiceCatalogErrorAlert($errorMessage)
    }

    /// [batch22-A] One language scheme for every library that carries
    /// language data: app-language-first toggle (on by default, Fish's
    /// original behaviour, now also FineVoice's) plus an explicit
    /// language-code field (FineVoice's original field, now also
    /// Fish's and the local libraries'). The code wins over the
    /// toggle. Fish keeps its My Voices Only toggle above both.
    @ViewBuilder
    private var filterSection: some View {
        if vendor.supportsLanguageFilter {
            Section {
                if vendor == .fishAudio {
                    Toggle(AppLocalized("My Voices Only",
                                        comment: "Fish Audio catalog filter: only voices cloned by this account"),
                           isOn: $selfOnly)
                        .onChange(of: selfOnly) { _ in
                            Task { await load(reset: true) }
                        }
                }
                Toggle(AppLocalized("App Language First (\(voiceAppLanguageCode()))",
                                    comment: "Voice catalog filter: show voices in the app language first; the interpolated value is the language code"),
                       isOn: $appLanguageFirst)
                    .onChange(of: appLanguageFirst) { _ in
                        // Server-filtered libraries reload; local ones
                        // re-sort through visibleItems.
                        if vendor.filtersLanguageOnServer {
                            Task { await load(reset: true) }
                        }
                    }
                MinisLabeledContent {
                    TextField(AppLocalized("All languages",
                                           comment: "Voice catalog language filter placeholder"),
                              text: $languageCode)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            if vendor.filtersLanguageOnServer {
                                Task { await load(reset: true) }
                            }
                        }
                } label: {
                    Text(AppLocalized("Language Code",
                                      comment: "Voice catalog language filter label"))
                }
            } footer: {
                Text(AppLocalized("On by default: voices in the app's language are listed first. Turn it off to browse every language. A language code (for example zh-CN or en-US; zh and en also work) filters to that language instead; clear it and press Return to go back.",
                                  comment: "Voice catalog language filter footer"))
            }
        }
    }

    /// Voice ids already in Voice Output, in one pass — per-row checks do
    /// not scale to Azure's hundreds of rows.
    private var installedVoiceIds: Set<String> {
        guard let groupId = store.voiceOutputGroupId,
              let group = store.group(for: groupId) else { return [] }
        let entryVoiceIds = Set(store.entries(for: instanceId).map(\.baseModel.id))
        let prefix = "\(instanceId)/"
        let memberVoiceIds = Set(group.memberEntryIds.compactMap { entryId -> String? in
            entryId.hasPrefix(prefix) ? String(entryId.dropFirst(prefix.count)) : nil
        })
        return entryVoiceIds.intersection(memberVoiceIds)
    }

    @ViewBuilder
    private var resultsSection: some View {
        Section {
            if vendor.libraryNeedsKey && !hasKey {
                VoiceVendorNoKeyRows(instanceId: instanceId)
            }
            if let loadError {
                VStack(alignment: .leading, spacing: 8) {
                    Label(AppLocalized("Could not load the voice library",
                                       comment: "Voice catalog load failure title"),
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Button {
                        Task { await load(reset: true) }
                    } label: {
                        Label(AppLocalized("Retry", comment: "Voice catalog load retry button"),
                              systemImage: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
                .padding(.vertical, 2)
            }
            if isLoading && items.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(AppLocalized("Loading voices…",
                                      comment: "Voice catalog loading row"))
                        .foregroundStyle(.secondary)
                }
            } else if hasLoaded && visibleItems.isEmpty {
                Text(AppLocalized("No voices found.",
                                  comment: "Voice catalog empty state"))
                    .foregroundStyle(.secondary)
            }
            ForEach(visibleItems, id: \.id) { item in
                // [batch21-A] Equatable rows: this view observes the whole
                // ProviderConfigStore, so any store publish (sync, quota,
                // installing a voice) re-evaluates the body; without the
                // gate every visible row re-renders and re-measures, and
                // iOS 15's List answers that churn by reloading cells and
                // snapping the offset to the top.
                VoiceCatalogRow(
                    item: item,
                    isInstalled: installedVoiceIds.contains(item.id),
                    isPreviewLoading: previewLoadingId == item.id,
                    isPlaying: playingId == item.id,
                    onPreview: { preview(item) },
                    onUse: { use(item) })
                .equatable()
            }
            if canLoadMore {
                Button {
                    Task { await load(reset: false) }
                } label: {
                    HStack(spacing: 8) {
                        if isLoading {
                            ProgressView().controlSize(.small)
                        }
                        Text(AppLocalized("Load More Voices",
                                          comment: "Voice catalog pagination button"))
                    }
                }
                .disabled(isLoading)
            }
        } header: {
            if (vendor.searchesLocally || vendor == .fineVoice) && hasLoaded {
                Text(AppLocalized("\(visibleItems.count) voices",
                                  comment: "Voice catalog header: voices shown after filtering"))
            }
        }
    }

    /// Manual entry of an official voice / model id the list does not
    /// show (a cloned voice, a speaker enabled in the console, a new
    /// Deepgram voice-model): preview tests it, Use installs it.
    @ViewBuilder
    private var manualAddSection: some View {
        Section {
            HStack(spacing: 8) {
                TextField(AppLocalized("Official voice or model ID",
                                       comment: "Voice catalog manual voice id field placeholder"),
                          text: $manualVoiceId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(AppLocalized("Preview", comment: "Voice catalog manual voice preview button")) {
                    if let item = manualItem { preview(item) }
                }
                .disabled(manualItem == nil)
                Button(AppLocalized("Add", comment: "Voice catalog manual voice add button")) {
                    if let item = manualItem { use(item) }
                }
                .disabled(manualItem == nil)
            }
        } header: {
            Text(AppLocalized("Add by ID", comment: "Voice catalog manual add section header"))
        } footer: {
            Text(AppLocalized("Paste an official voice or model ID that is not listed. Preview synthesizes a sample with your key, so it also tests whether the account can use it.",
                              comment: "Voice catalog manual add footer"))
        }
    }

    private var manualItem: VoiceCatalogItem? {
        let id = manualVoiceId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return nil }
        return VoiceCatalogItem(id: id, title: id, description: "",
                                language: "", sampleURL: nil)
    }

    // MARK: Loading

    /// [batch21-A] First occurrence wins, order preserved. A vendor reply
    /// (or static table) carrying the same voice id twice gave the
    /// ForEach duplicate identities — undefined diffing in SwiftUI's
    /// List, one of the ways the scroll position reset itself.
    private static func deduped(_ batch: [VoiceCatalogItem]) -> [VoiceCatalogItem] {
        var seen = Set<String>()
        return batch.filter { seen.insert($0.id).inserted }
    }

    @MainActor
    private func load(reset: Bool) async {
        guard !isLoading else { return }
        // Static tables need no key and no network.
        if let staticVoices = vendor.staticVoices {
            items = Self.deduped(staticVoices)
            canLoadMore = false
            hasLoaded = true
            return
        }
        guard let credentials = VoiceVendorCredentials.load(instance: instance) else {
            hasKey = false
            return
        }
        isLoading = true
        if reset { loadError = nil }
        defer { isLoading = false }
        let page = reset ? 1 : nextPage
        do {
            let batch = try await fetchPage(credentials: credentials, page: page)
            if reset {
                items = Self.deduped(batch)
            } else {
                // Append-only: existing rows keep their identity and
                // position, so pagination never re-diffs the rows above.
                let known = Set(items.map(\.id))
                items.append(contentsOf: Self.deduped(batch).filter { !known.contains($0.id) })
            }
            // [batch24] A FineVoice search load may have auto-paged
            // several unfiltered pages; fetchPage already advanced
            // nextPage past them.
            if !(vendor == .fineVoice && fineVoiceLocalSearch && reset) {
                nextPage = page + 1
            }
            // Only Fish / FineVoice paginate; the other APIs return the
            // whole library in one reply.
            canLoadMore = (vendor == .fishAudio || vendor == .fineVoice)
                && !batch.isEmpty && !fineVoiceExhausted
            hasLoaded = true
            loadError = nil
        } catch {
            // In-page, with the vendor's reason and a retry — a failed
            // library connection must say why. [batch21-B]
            loadError = voiceCatalogErrorMessage(error)
            hasLoaded = true
        }
    }

    @MainActor
    private func fetchPage(credentials: VoiceVendorCredentials, page: Int) async throws -> [VoiceCatalogItem] {
        switch vendor {
        case .fishAudio:
            let appLanguage = voiceAppLanguageCode()
            let explicit = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
            let batch = try await VoiceVendorCatalog.fishVoices(
                key: credentials.key, baseURL: credentials.baseURL,
                page: page,
                query: searchText.trimmingCharacters(in: .whitespacesAndNewlines),
                selfOnly: selfOnly,
                // [batch22-A] An explicit language code filters (even
                // My Voices — the user typed it); otherwise
                // app-language voices first by default, but "My Voices
                // Only" is never app-language-filtered, or the user's
                // own clones in another language would vanish.
                // [batch21-B]
                language: !explicit.isEmpty ? explicit
                    : (appLanguageFirst && !selfOnly) ? appLanguage : nil,
                providerId: credentials.providerId)
            // Stable partition: multilingual voices the filter returned
            // for another of their languages still sort behind the ones
            // whose first language is the requested one.
            let rankLanguage = !explicit.isEmpty ? explicit
                : appLanguageFirst ? appLanguage : nil
            guard let rankLanguage else { return batch }
            return VoiceVendorCatalog.appLanguageFirst(batch, appLanguage: rankLanguage)
        case .fineVoice:
            // [batch22-A] Same scheme as Fish: an explicit code wins,
            // otherwise app-language voices first by default (the
            // server `language` filter, zh expanded to zh-CN by
            // fineVoiceLanguage), toggle off + no code = every language.
            let explicit = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
            let appLanguage = voiceAppLanguageCode()
            let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let language: String? = !explicit.isEmpty ? explicit
                : appLanguageFirst ? appLanguage : nil
            // [batch24] Never send the server `keyword`: it matches
            // names only and returns the unfiltered page for Chinese
            // queries (searching 女 / 温柔 showed everything). Page
            // the unfiltered library and filter locally instead. On
            // the first search load, auto-page until enough matches
            // are in hand (or a page cap), so a subtitle match deep
            // in the library is found without manual Load More taps;
            // Load More then keeps paging unfiltered.
            fineVoiceLocalSearch = !keyword.isEmpty
            var batch: [VoiceCatalogItem] = []
            var fetchedPage = page
            while true {
                let pageBatch = try await VoiceVendorCatalog.fineVoices(
                    key: credentials.key, baseURL: credentials.baseURL,
                    page: fetchedPage,
                    language: language,
                    keyword: nil,
                    appLanguage: appLanguage,
                    providerId: credentials.providerId)
                batch.append(contentsOf: pageBatch)
                fineVoiceExhausted = pageBatch.count < 50
                if keyword.isEmpty || page != 1 || fineVoiceExhausted
                    || fetchedPage >= page + 9 {
                    break
                }
                let matches = batch.filter {
                    VoiceVendorCatalog.catalogItemMatches(
                        $0, query: keyword, appLanguage: appLanguage)
                }.count
                if matches >= 30 { break }
                fetchedPage += 1
            }
            if fineVoiceLocalSearch && page == 1 {
                nextPage = fetchedPage + 1
            }
            let rankLanguage = !explicit.isEmpty ? explicit
                : appLanguageFirst ? appLanguage : nil
            guard let rankLanguage else { return batch }
            return VoiceVendorCatalog.appLanguageFirst(batch, appLanguage: rankLanguage)
        case .elevenLabs:
            return try await VoiceVendorCatalog.elevenVoices(
                key: credentials.key, baseURL: credentials.baseURL,
                providerId: credentials.providerId)
        case .azure:
            return try await VoiceVendorCatalog.azureVoices(
                key: credentials.key, baseURL: credentials.baseURL,
                providerId: credentials.providerId)
        case .minimax:
            return try await VoiceVendorCatalog.minimaxVoices(
                key: credentials.key, baseURL: credentials.baseURL,
                providerId: credentials.providerId)
        case .deepgram:
            return try await VoiceVendorCatalog.deepgramVoices(
                key: credentials.key, baseURL: credentials.baseURL,
                providerId: credentials.providerId)
        case .openAI, .mimo, .alibaba, .doubao, .xunfei:
            return vendor.staticVoices ?? []
        }
    }

    // MARK: Preview / use

    private func preview(_ item: VoiceCatalogItem) {
        if playingId == item.id {
            audioPlayer?.stop()
            playingId = nil
            return
        }
        guard let sampleURL = item.sampleURL else {
            // No official sample: synthesize one through the vendor's normal
            // path with an unsaved speech-only entry (as Add Custom Voice).
            auditionEntry = makeAuditionEntry(item)
            return
        }
        previewLoadingId = item.id
        Task { @MainActor in
            defer { previewLoadingId = nil }
            do {
                let (data, _) = try await URLSession.shared.data(from: sampleURL)
                let duration = try playSample(data)
                playingId = item.id
                try? await Task.sleep(nanoseconds: UInt64(max(duration, 0) * 1_000_000_000))
                if playingId == item.id { playingId = nil }
            } catch {
                errorMessage = voiceCatalogErrorMessage(error)
            }
        }
    }

    private func playSample(_ data: Data) throws -> TimeInterval {
        #if os(iOS)
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try AVAudioSession.sharedInstance().setActive(true)
        #endif
        let player = try AVAudioPlayer(data: data)
        player.prepareToPlay()
        player.play()
        audioPlayer = player  // retain — must outlive playback
        return player.duration
    }

    private func makeAuditionEntry(_ item: VoiceCatalogItem) -> ModelEntry? {
        guard let instance else { return nil }
        return makeVoiceAuditionEntry(instance: instance, voiceId: item.id,
                                      displayName: item.title)
    }

    private func use(_ item: VoiceCatalogItem) {
        guard let instance else { return }
        let added = VoiceVendorEntryInstaller.install(
            store: store, instance: instance, voiceId: item.id, displayName: item.title)
        MinisToast.show(added
            ? AppLocalized("Added to Voice Output",
                           comment: "Toast after adding a catalog voice to the Voice Output group")
            : AppLocalized("Already in Voice Output",
                           comment: "Toast when a catalog voice is already in the Voice Output group"))
    }
}

private struct VoiceCatalogRow: View, Equatable {
    let item: VoiceCatalogItem
    let isInstalled: Bool
    let isPreviewLoading: Bool
    let isPlaying: Bool
    let onPreview: () -> Void
    let onUse: () -> Void

    /// Closures are recreated on every parent render and always capture
    /// the same item, so equality is the rendered inputs only.
    static func == (lhs: VoiceCatalogRow, rhs: VoiceCatalogRow) -> Bool {
        lhs.item == rhs.item
            && lhs.isInstalled == rhs.isInstalled
            && lhs.isPreviewLoading == rhs.isPreviewLoading
            && lhs.isPlaying == rhs.isPlaying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.title)
                    .font(.body.weight(.medium))
                if !item.language.isEmpty {
                    // [batch23-B] Language name in the app language
                    // (zh-CN → 中文（中国）), not the raw code.
                    Text(VoiceVendorCatalog.localizedLanguageName(
                        item.language, appLanguage: voiceAppLanguageCode()))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isInstalled {
                    Label(AppLocalized("Added", comment: "Voice catalog row: already in Voice Output"),
                          systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                }
            }
            if !item.description.isEmpty {
                Text(item.description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            // [batch24] Derived readable title: the vendor's own name
            // stays visible small (the id line below may be a UUID).
            if !item.originalTitle.isEmpty, item.originalTitle != item.id {
                Text(item.originalTitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text(item.id)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 16) {
                Button(action: onPreview) {
                    if isPreviewLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(isPlaying
                                ? AppLocalized("Stop", comment: "Voice catalog preview stop button")
                                : AppLocalized("Preview", comment: "Voice catalog preview button"),
                              systemImage: isPlaying ? "stop.circle" : "play.circle")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(isPreviewLoading)
                Button(action: onUse) {
                    Label(AppLocalized("Use This Voice", comment: "Voice catalog use button"),
                          systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .disabled(isInstalled)
                Spacer()
            }
            .font(.subheadline)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Clone a voice

struct VoiceCloneView: View {
    let instanceId: String
    let vendor: VoiceServiceVendorKind

    var body: some View {
        Group {
            if vendor == .fishAudio {
                FishCloneForm(instanceId: instanceId)
            } else {
                FineCloneForm(instanceId: instanceId)
            }
        }
        .navigationTitle(AppLocalized("Clone a Voice",
                                      comment: "Voice cloning page title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Shared status / check-status rows for both clone forms.
private struct VoiceCloneStatusRows: View {
    let statusText: String?
    /// True once a clone was submitted, even if the vendor reported no state.
    let isVisible: Bool
    let isChecking: Bool
    let onCheck: () -> Void

    var body: some View {
        if isVisible {
            MinisLabeledContent {
                Text(statusText ?? "—")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            } label: {
                Text(AppLocalized("Status", comment: "Voice clone status row label"))
            }
            Button(action: onCheck) {
                HStack(spacing: 8) {
                    if isChecking {
                        ProgressView().controlSize(.small)
                    }
                    Text(AppLocalized("Check Status",
                                      comment: "Voice clone status refresh button"))
                }
            }
            .disabled(isChecking)
        }
    }
}

private struct FishCloneForm: View {
    let instanceId: String

    @ObservedObject private var store = ProviderConfigStore.shared
    @State private var hasKey = false
    @State private var title = ""
    @State private var transcript = ""
    @State private var pickedFileURL: URL?
    @State private var pickedFileName: String?
    @State private var isUploading = false
    @State private var isChecking = false
    @State private var clonedVoiceId: String?
    @State private var statusText: String?
    @State private var errorMessage: String?

    private var instance: ProviderInstance? { store.instance(for: instanceId) }
    private var canUpload: Bool {
        hasKey && !isUploading && pickedFileURL != nil
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        List {
            if !hasKey {
                Section {
                    VoiceVendorNoKeyRows(instanceId: instanceId)
                }
            }
            Section {
                TextField(AppLocalized("Voice name", comment: "Fish clone name field placeholder"),
                          text: $title)
                Button {
                    VoiceFilePicker.present(types: Self.audioTypes) { result in
                        handleFilePick(result)
                    }
                } label: {
                    Label(pickedFileName
                            ?? AppLocalized("Choose Audio File",
                                            comment: "Fish clone file picker button"),
                          systemImage: "doc.badge.plus")
                }
            } header: {
                Text(AppLocalized("Local Audio", comment: "Fish clone local audio section header"))
            } footer: {
                Text(AppLocalized("Use 10–30 seconds of clear speech with little background noise. WAV, MP3 or FLAC.",
                                  comment: "Fish clone audio requirements footer"))
            }
            Section {
                TextEditor(text: $transcript)
                    .frame(minHeight: 72)
            } header: {
                Text(AppLocalized("Transcript (Optional)",
                                  comment: "Fish clone transcript section header"))
            } footer: {
                Text(AppLocalized("The exact words spoken in the audio. Leave empty to let Fish Audio transcribe it.",
                                  comment: "Fish clone transcript footer"))
            }
            Section {
                Button {
                    Task { await upload() }
                } label: {
                    HStack(spacing: 8) {
                        if isUploading {
                            ProgressView().controlSize(.small)
                        }
                        Text(AppLocalized("Upload and Clone",
                                          comment: "Fish clone submit button"))
                    }
                }
                .disabled(!canUpload)
                VoiceCloneStatusRows(statusText: statusText,
                                     isVisible: clonedVoiceId != nil,
                                     isChecking: isChecking) {
                    Task { await checkStatus() }
                }
            } footer: {
                Text(AppLocalized("A successful clone is added to Voice Output right away; it may still be training on Fish Audio's side.",
                                  comment: "Fish clone submit footer"))
            }
        }
        .onAppear {
            hasKey = VoiceVendorCredentials.hasKey(instanceId: instanceId)
        }
        .voiceCatalogErrorAlert($errorMessage)
    }

    private static var audioTypes: [UTType] {
        var types: [UTType] = [.wav, .mp3]
        if let flac = UTType(filenameExtension: "flac") { types.append(flac) }
        return types
    }

    private func handleFilePick(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            if (error as NSError).code != CocoaError.userCancelled.rawValue {
                errorMessage = voiceCatalogErrorMessage(error)
            }
        case .success(let url):
            let ext = url.pathExtension.lowercased()
            guard ["wav", "mp3", "flac"].contains(ext) else {
                errorMessage = AppLocalized("Choose a WAV, MP3 or FLAC file.",
                                            comment: "Fish clone unsupported file type error")
                return
            }
            // Copy out of the security-scoped location so the upload can
            // read the file after the picker has gone away.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("minis-fish-clone-\(UUID().uuidString).\(ext)")
            do {
                try FileManager.default.copyItem(at: url, to: destination)
            } catch {
                errorMessage = voiceCatalogErrorMessage(error)
                return
            }
            pickedFileURL = destination
            pickedFileName = url.lastPathComponent
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = url.deletingPathExtension().lastPathComponent
            }
        }
    }

    @MainActor
    private func upload() async {
        guard let credentials = VoiceVendorCredentials.load(instance: instance),
              let fileURL = pickedFileURL, let instance else {
            hasKey = false
            return
        }
        isUploading = true
        defer { isUploading = false }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result = try await VoiceVendorCatalog.fishClone(
                key: credentials.key, baseURL: credentials.baseURL,
                title: name, fileURL: fileURL,
                transcript: words.isEmpty ? nil : words,
                providerId: credentials.providerId)
            clonedVoiceId = result.id
            statusText = result.state
            VoiceVendorEntryInstaller.install(
                store: store, instance: instance, voiceId: result.id, displayName: name)
            MinisToast.show(AppLocalized("Added to Voice Output",
                                         comment: "Toast after adding a cloned voice to the Voice Output group"))
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }

    @MainActor
    private func checkStatus() async {
        guard let credentials = VoiceVendorCredentials.load(instance: instance),
              let clonedVoiceId else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            statusText = try await VoiceVendorCatalog.fishModelState(
                key: credentials.key, baseURL: credentials.baseURL, id: clonedVoiceId,
                providerId: credentials.providerId)
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }
}

private struct FineCloneForm: View {
    let instanceId: String

    @ObservedObject private var store = ProviderConfigStore.shared
    @State private var hasKey = false
    @State private var name = ""
    @State private var languageCode = "en"
    @State private var gender = "female"
    @State private var audioURLText = ""
    @State private var isSubmitting = false
    @State private var isChecking = false
    @State private var submittedName: String?
    @State private var statusText: String?
    @State private var errorMessage: String?

    private var instance: ProviderInstance? { store.instance(for: instanceId) }
    private var audioURL: URL? {
        let text = audioURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text),
              url.scheme == "http" || url.scheme == "https",
              url.host != nil else { return nil }
        return url
    }
    private var canSubmit: Bool {
        hasKey && !isSubmitting && audioURL != nil
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !languageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        List {
            if !hasKey {
                Section {
                    VoiceVendorNoKeyRows(instanceId: instanceId)
                }
            }
            Section {
                TextField(AppLocalized("Voice name", comment: "FineVoice clone name field placeholder"),
                          text: $name)
                MinisLabeledContent {
                    TextField("en", text: $languageCode)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } label: {
                    Text(AppLocalized("Language Code",
                                      comment: "FineVoice clone language field label"))
                }
                Picker(AppLocalized("Gender", comment: "FineVoice clone gender picker label"),
                       selection: $gender) {
                    Text(AppLocalized("Female", comment: "FineVoice clone gender option")).tag("female")
                    Text(AppLocalized("Male", comment: "FineVoice clone gender option")).tag("male")
                }
            } header: {
                Text(AppLocalized("Voice", comment: "FineVoice clone voice section header"))
            }
            Section {
                TextField("https://example.com/voice.wav", text: $audioURLText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text(AppLocalized("Audio URL", comment: "FineVoice clone audio URL section header"))
            } footer: {
                Text(AppLocalized("FineVoice only accepts a remote audio URL. Upload a local file somewhere publicly reachable first, then paste its direct link here.",
                                  comment: "FineVoice clone audio URL footer"))
            }
            Section {
                Button {
                    Task { await submit() }
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView().controlSize(.small)
                        }
                        Text(AppLocalized("Clone Voice",
                                          comment: "FineVoice clone submit button"))
                    }
                }
                .disabled(!canSubmit)
                VoiceCloneStatusRows(statusText: statusText,
                                     isVisible: submittedName != nil,
                                     isChecking: isChecking) {
                    Task { await checkStatus() }
                }
            } footer: {
                Text(AppLocalized("A successful clone is added to Voice Output under this name right away; it may still be training on FineVoice's side.",
                                  comment: "FineVoice clone submit footer"))
            }
        }
        .onAppear {
            hasKey = VoiceVendorCredentials.hasKey(instanceId: instanceId)
        }
        .voiceCatalogErrorAlert($errorMessage)
    }

    @MainActor
    private func submit() async {
        guard let credentials = VoiceVendorCredentials.load(instance: instance),
              let audioURL, let instance else {
            hasKey = false
            return
        }
        isSubmitting = true
        defer { isSubmitting = false }
        let voiceName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result = try await VoiceVendorCatalog.fineClone(
                key: credentials.key, baseURL: credentials.baseURL,
                name: voiceName,
                languageCode: languageCode.trimmingCharacters(in: .whitespacesAndNewlines),
                gender: gender,
                audioURL: audioURL,
                providerId: credentials.providerId)
            submittedName = voiceName
            statusText = result
            // FineVoice addresses the cloned voice by name.
            VoiceVendorEntryInstaller.install(
                store: store, instance: instance, voiceId: voiceName, displayName: voiceName)
            MinisToast.show(AppLocalized("Added to Voice Output",
                                         comment: "Toast after adding a cloned voice to the Voice Output group"))
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }

    @MainActor
    private func checkStatus() async {
        guard let credentials = VoiceVendorCredentials.load(instance: instance),
              let submittedName else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            statusText = try await VoiceVendorCatalog.fineModelState(
                key: credentials.key, baseURL: credentials.baseURL, name: submittedName,
                providerId: credentials.providerId)
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }
}
