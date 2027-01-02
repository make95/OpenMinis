import SwiftUI

// MARK: - Shadow Voice Provider detail [T-mimo-shadow-voice]
//
// A read-only mirror of a Chat/OpenAI instance's voice capability, shown in
// Voice Services. It does NOT own credentials or a base URL — those come from
// the underlying instance (edit them in that instance's detail page). This view
// lists the instance's audio-modality models (ASR / TTS) and offers a per-user
// toggle to hide this shadow row from Voice Services.

struct ShadowVoiceProviderDetailView: View {
    let instanceId: String
    /// [batch22-C] True when pushed from the provider settings page.
    /// That page is already on the navigation stack below this one, so
    /// the "Open Provider Settings" link is hidden here — otherwise the
    /// two pages link to each other forever (provider settings → voice
    /// service → provider settings → …), each push a fresh copy.
    var openedFromProviderSettings = false
    @ObservedObject private var store = ProviderConfigStore.shared
    @State private var quickTestEntry: ModelEntry?
    /// [FEAT-261105-05] Add Custom Voice sheet.
    @State private var showAddCustomVoice = false
    /// [T-tts-vendor-settings] Quota console / official rewards page, opened
    /// in the in-app browser. Owned here, as in ProviderInstanceDetailView:
    /// a .sheet on a Section inside a List has no stable host.
    @State private var quotaConsoleURL: URL?

    private var instance: ProviderInstance? { store.instance(for: instanceId) }
    private var shadow: ProviderConfigStore.ShadowVoiceProvider? {
        store.shadowVoiceProviders().first { $0.instanceId == instanceId }
    }
    /// [FEAT-261105-05] Vendors that take a custom voice id get the entry.
    private var customVoiceVendor: OpenAICompatibleVoiceVendor? { instance?.customVoiceVendor }
    private var offersCustomVoice: Bool { CustomVoiceEntryPolicy.offersCustomVoice(customVoiceVendor) }
    /// [T-tts-vendor-settings] Voice vendors get the vendor sections
    /// (credits, voice library, model picker + parameters, cloning).
    private var voiceServiceVendor: VoiceServiceVendorKind? {
        instance.flatMap { VoiceServiceVendorKind(instance: $0) }
    }

    /// [batch21-B] Only the voices the user added (see VoiceUserVoices).
    /// [batch22-C] Hidden ones stay listed (dimmed, badged) so they can
    /// be shown again from the same row — hiding used to live on the
    /// provider page's model list, which no longer duplicates voices.
    private var userVoices: [ModelEntry] {
        VoiceUserVoices.entries(store: store, instanceId: instanceId,
                                includeHidden: true)
    }

    @ViewBuilder
    private var vendorSections: some View {
        if let vendor = voiceServiceVendor {
            // [batch22-C] No credits section here: quota / rewards live
            // in the single quota section above (it carries the Fish
            // rewards link too), instead of a second section repeating
            // the same balance figures.
            VoiceVendorLibrarySection(instanceId: instanceId, vendor: vendor)
            VoiceVendorParametersSection(instanceId: instanceId, vendor: vendor)
            VoiceVendorCloneSection(instanceId: instanceId, vendor: vendor)
        }
    }

    var body: some View {
        List {
            Section {
                MinisLabeledContent {
                    Text(instance?.label ?? "—")
                        .foregroundStyle(.secondary)
                } label: {
                    Label {
                        Text("Credential from", comment: "Shadow voice credential label")
                    } icon: {
                        styledIcon("key.fill", color: .blue)
                    }
                }
                if let base = instance?.effectiveCustomBaseURL {
                    MinisLabeledContent {
                        Text(base)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } label: {
                        Label {
                            Text("Endpoint", comment: "Shadow voice endpoint label")
                        } icon: {
                            styledIcon("link", color: .teal)
                        }
                    }
                }
            } footer: {
                Text("This voice service shares the API key and endpoint of its provider. To change them, edit that provider.",
                     comment: "Shadow voice provenance note")
            }

            // [batch22-C] Same-vendor key sharing (SharedVendorKeySection)
            // lives only on the provider settings page, next to the key
            // it copies — it used to be duplicated here verbatim.

            // [batch22-C] The one quota & rewards section for every
            // voice instance, in the same position on every voice page:
            // the section itself decides what the vendor can report (a
            // real figure, FineVoice points/check-in, an unsupported
            // note, console / rewards links). The provider settings
            // page no longer repeats it for an instance with voice
            // models, and vendorSections carries no second copy.
            if let instance {
                ProviderQuotaSection(instance: instance, consoleURL: $quotaConsoleURL,
                                     headerTitle: AppLocalized("Credits & Rewards",
                                                               comment: "Voice vendor credits section header"),
                                     rewardsURL: voiceServiceVendor?.rewardsURL)
            }

            // [T-tts-vendor-settings] Vendor sections (library, model
            // picker, parameters; credits/cloning where they apply).
            vendorSections

            if let asr = shadow?.inputModels, !asr.isEmpty {
                Section(AppLocalized("Speech to Text", comment: "ASR section")) {
                    ForEach(asr) { entry in
                        modelRow(entry, systemImage: "waveform.and.mic", color: .purple)
                    }
                }
            }

            // [batch21-B] Text to Speech shows ONLY the voices the user
            // added (from the official library, imported, cloned or
            // typed in) with preview — never the seeded official model /
            // voice entries. Official models live in the speech
            // parameters picker and the availability test below. Swipe
            // left deletes an added voice. Shown even with none added
            // yet, so the way in (library / Add Custom Voice) is visible.
            Section {
                if userVoices.isEmpty {
                    Text(AppLocalized("No voices added yet. Pick one from the official voice library above, or add a voice ID by hand.",
                                      comment: "TTS section empty state: no user-added voices"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(userVoices) { entry in
                    userVoiceRow(entry)
                }
                if offersCustomVoice {
                    Button {
                        showAddCustomVoice = true
                    } label: {
                        Label(AppLocalized("Add Custom Voice", comment: "Title of the form that adds a custom voice id"),
                              systemImage: "plus.circle")
                    }
                }
            } header: {
                // [batch22-C] Named for what it lists — the voices the
                // user added — on every voice interface, instead of the
                // provider page's old "Models" list (which mixed user
                // voices in with official models).
                Text(AppLocalized("Added Voices",
                                  comment: "TTS section header: voices the user added"))
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppLocalized("Only voices you added are listed. Tap one to preview it; swipe left to hide, show or delete it. Hidden voices stay listed here but leave the voice picker.",
                                      comment: "Added voices footer: preview, hide/show and delete by swiping"))
                    if offersCustomVoice,
                       let hint = CustomVoiceEntryPolicy.hint(for: customVoiceVendor) {
                        Text(hint)
                    }
                }
            }

            // [batch21-B] Separate model-availability test for every
            // voice interface (default + manual models), instead of
            // listing official models in the TTS area above.
            VoiceModelTestSection(instanceId: instanceId, vendor: voiceServiceVendor)

            // [batch17-B] The full provider editor (label, key, endpoint,
            // delete). A voice-only instance no longer appears in the AI
            // provider list, so this is its way back to those settings —
            // hiding it there must not orphan it. [batch22-C] Hidden
            // when this page was itself pushed from provider settings:
            // that page is one back-tap away, and linking to a fresh
            // copy of it is what made the two pages nest endlessly.
            if !openedFromProviderSettings {
                Section {
                    NavigationLink {
                        ProviderInstanceDetailView(instanceId: instanceId,
                                                   openedFromVoiceService: true)
                    } label: {
                        Label(AppLocalized("Open Provider Settings"), systemImage: "gearshape")
                    }
                }
            }

            Section {
                Toggle(isOn: Binding(
                    get: { !store.isVoiceShadowDisabled(instanceId) },
                    set: { store.setVoiceShadowDisabled(!$0, for: instanceId) }
                )) {
                    Text("Show in Voice Services", comment: "Shadow voice enable toggle")
                }
            } footer: {
                Text("Turn off to hide this voice service. The provider's text models are unaffected.",
                     comment: "Shadow voice toggle note")
            }
        }
        .navigationTitle(shadow?.displayName ?? instance?.label ?? AppLocalized("Voice Service"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $quotaConsoleURL) { url in
            MinisLinkPreviewView(url: url, browserPool: nil)
        }
        .sheet(isPresented: $showAddCustomVoice) {
            AddCustomModelSheet(instanceId: instanceId, voiceMode: true)
        }
        .sheet(item: $quickTestEntry) { entry in
            // [T-quicktest-stale-session] Fresh identity per model — see
            // UnifiedModelPicker: swipe-dismiss could reuse the previous
            // sheet identity and its stale TestSession.
            ModelQuickTestSheet(entry: entry)
                .id(entry.id)
                .minisPresentationDetents([.medium, .large])
        }
    }

    private func styledIcon(_ systemName: String, color: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 9))
            .foregroundStyle(.white)
            .frame(width: 21, height: 21)
            .background(color, in: Circle())
    }

    /// One user-added voice: tap previews it (Quick Test synthesis);
    /// swipe left hides/shows it in the voice picker or deletes it
    /// from the added voices. [batch21-B] [batch22-C] The hide/show
    /// toggle moved here from the provider page's model list, so every
    /// voice interface manages its added voices in this one place.
    private func userVoiceRow(_ entry: ModelEntry) -> some View {
        Button {
            quickTestEntry = entry
        } label: {
            HStack(spacing: 10) {
                styledIcon(entry.isHidden ? "eye.slash.fill" : "speaker.wave.2.fill",
                           color: entry.isHidden ? .gray : .green)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(entry.model.displayName)
                            .foregroundStyle(entry.isHidden
                                             ? Color.secondary : Color(UIColor.label))
                            .lineLimit(1)
                        if entry.isHidden {
                            Text("Hidden", comment: "Voice shadow disabled badge")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15), in: Capsule())
                        }
                    }
                    if entry.model.displayName != entry.baseModel.id {
                        Text(entry.baseModel.id)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer()
                Label(AppLocalized("Preview", comment: "User voice row preview button"),
                      systemImage: "play.circle")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                VoiceUserVoices.delete(store: store, entry: entry)
            } label: {
                Label(AppLocalized("Delete", comment: "Delete an added voice (swipe action)"),
                      systemImage: "trash")
            }
            Button {
                VoiceUserVoices.setHidden(store: store, entry: entry,
                                          hidden: !entry.isHidden)
            } label: {
                Label(entry.isHidden
                      ? AppLocalized("Show", comment: "Show a hidden added voice (swipe action)")
                      : AppLocalized("Hide", comment: "Hide an added voice (swipe action)"),
                      systemImage: entry.isHidden ? "eye" : "eye.slash")
            }
            .tint(.orange)
        }
    }

    private func modelRow(_ entry: ModelEntry, systemImage: String, color: Color) -> some View {
        Button {
            quickTestEntry = entry
        } label: {
            HStack(spacing: 10) {
                styledIcon(systemImage, color: color)
                Text(entry.baseModel.displayName)
                    .foregroundStyle(Color(UIColor.label))
                Spacer()
                Image(systemName: "bolt.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - Shared vendor API key [batch17-B]

/// One vendor, two sides (chat in the AI list, voice in Voice Services),
/// usually one API key. Shown on the provider settings page only
/// [batch22-C] (the voice page used to duplicate it verbatim; the voice
/// page reaches it through "Open Provider Settings") — this section
/// states that, and when another
/// instance of the same vendor already holds a key it offers it:
///
///   - this side has no key: "Use the key from …" copies it here;
///   - both sides have different keys: "Switch to the key from …" copies
///     that key over this side's (after confirmation — the replaced key is
///     not kept here, the other provider keeps its own, so switching back
///     is the same offer on the other page while that key still exists
///     there);
///   - both sides already share one key: a checkmark row says so.
///
/// Copying is a plain read + write through the existing
/// `ProviderKeychainHelper.loadAPIKey` / `saveAPIKey` pair — no new storage,
/// so multi-key work elsewhere is unaffected (with a keyring, the copy
/// becomes the key in use). Same-vendor matching is
/// `ProviderVendorIdentity` (template id / endpoint host / voice marker /
/// shared host); every offer is labelled with the instance it would copy
/// from, and nothing happens without a tap. A vendor whose chat and voice
/// keys are issued separately (Doubao) carries its own caveat here.
struct SharedVendorKeySection: View {
    let instanceId: String
    /// Called after a copy lands, so a page with a key field can refresh it.
    var onKeyChanged: (() -> Void)? = nil

    @ObservedObject private var store = ProviderConfigStore.shared
    @State private var pendingSwitch: Candidate?

    struct Candidate: Identifiable {
        let id: String
        let label: String
        let key: String
    }

    struct Snapshot {
        let ownKey: String?
        let candidates: [Candidate]
    }

    private var instance: ProviderInstance? { store.instance(for: instanceId) }

    private var identity: ProviderVendorIdentity.Identity? {
        instance.flatMap {
            ProviderVendorIdentity.identity(baseURL: $0.effectiveCustomBaseURL, providerType: $0.providerType)
        }
    }

    var body: some View {
        Group {
            if let instance, instance.credentialType == .apiKey, let identity {
                // The snapshot decides visibility (a candidate on offer), so
                // it cannot wait for onAppear: a section that starts hidden
                // has no view to appear. It is cached by credential revision
                // + instance-list fingerprint, so a body pass costs no
                // Keychain round-trips once warm (ProviderRowCredentialCache
                // is the same pattern for the provider list rows).
                let snapshot = SharedVendorKeySnapshotCache.shared.value(
                    for: instanceId, revision: store.authRevision,
                    fingerprint: Self.fingerprint(store.instances)
                ) {
                    Self.loadSnapshot(instance: instance, identity: identity, instances: store.instances)
                }
                if isVisible(identity, candidates: snapshot.candidates) {
                    Section {
                        Text(hint(for: identity))
                            .font(.subheadline)
                        if let note = identity.note {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(snapshot.candidates) { candidate in
                            candidateRow(candidate, ownKey: snapshot.ownKey)
                        }
                    } header: {
                        Text(AppLocalized("Shared API Key"))
                    } footer: {
                        if snapshot.ownKey != nil,
                           snapshot.candidates.contains(where: { $0.key != snapshot.ownKey }) {
                            Text(AppLocalized("Switching copies that key here and replaces this side's current key. The other provider keeps its key."))
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            AppLocalized("Switch to the key from \"\(pendingSwitch?.label ?? "")\""),
            isPresented: Binding(
                get: { pendingSwitch != nil },
                set: { if !$0 { pendingSwitch = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(AppLocalized("Switch to the key from \"\(pendingSwitch?.label ?? "")\""), role: .destructive) {
                if let candidate = pendingSwitch { copyKey(from: candidate) }
                pendingSwitch = nil
            }
            Button("Cancel", role: .cancel) { pendingSwitch = nil }
        } message: {
            Text(AppLocalized("Switching copies that key here and replaces this side's current key. The other provider keeps its key."))
        }
    }

    /// A mixed template vendor always gets the hint (its other side exists
    /// as a list entry even before it is added). A native / hand-made
    /// instance gets it only when a same-vendor key is actually on offer,
    /// or it already has voice models of its own — otherwise every OpenAI
    /// page would carry a section about a voice side it may not use.
    private func isVisible(_ identity: ProviderVendorIdentity.Identity, candidates: [Candidate]) -> Bool {
        if identity.templateId != nil && identity.hasChat && identity.hasVoice { return true }
        if !candidates.isEmpty { return true }
        return identity.hasChat && identity.hasVoice && store.hasVoiceModels(for: instanceId)
    }

    private func hint(for identity: ProviderVendorIdentity.Identity) -> String {
        if identity.hasChat && identity.hasVoice {
            return AppLocalized("\(identity.displayName) chat and voice can share one API key. Enter it once, or set a different key on each side.")
        }
        return AppLocalized("Another \(identity.displayName) provider is already configured. You can reuse its API key here.")
    }

    @ViewBuilder
    private func candidateRow(_ candidate: Candidate, ownKey: String?) -> some View {
        if let ownKey, candidate.key == ownKey {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppLocalized("Same key as \"\(candidate.label)\""))
                    Text(Self.mask(candidate.key))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        } else {
            Button {
                // Filling an empty side is not destructive; replacing a
                // key the user entered is, so that path confirms first.
                if ownKey == nil {
                    copyKey(from: candidate)
                } else {
                    pendingSwitch = candidate
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "key")
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ownKey == nil
                             ? AppLocalized("Use the key from \"\(candidate.label)\"")
                             : AppLocalized("Switch to the key from \"\(candidate.label)\""))
                            .foregroundStyle(Color(UIColor.label))
                        Text(Self.mask(candidate.key))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
        }
    }

    private func copyKey(from candidate: Candidate) {
        ProviderKeychainHelper.saveAPIKey(candidate.key, instanceId: instanceId)
        SharedVendorKeySnapshotCache.shared.invalidate(instanceId)
        onKeyChanged?()
    }

    /// This side's key and every same-vendor candidate's. Reads the
    /// Keychain only for instances that already match by vendor.
    private static func loadSnapshot(instance: ProviderInstance,
                                     identity: ProviderVendorIdentity.Identity,
                                     instances: [ProviderInstance]) -> Snapshot {
        let own = ProviderKeychainHelper.loadAPIKey(instanceId: instance.id)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = instances.compactMap { other -> Candidate? in
            guard other.id != instance.id, other.credentialType == .apiKey,
                  ProviderVendorIdentity.identity(baseURL: other.effectiveCustomBaseURL,
                                                  providerType: other.providerType)?.matchKey == identity.matchKey,
                  let key = ProviderKeychainHelper.loadAPIKey(instanceId: other.id),
                  !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return Candidate(id: other.id, label: other.label, key: key)
        }
        return Snapshot(ownKey: (own?.isEmpty == false) ? own : nil, candidates: candidates)
    }

    /// What the snapshot depends on besides credentials: which instances
    /// exist, under what label, pointing where.
    private static func fingerprint(_ instances: [ProviderInstance]) -> String {
        instances.map { "\($0.id)|\($0.label)|\($0.effectiveCustomBaseURL ?? "")|\($0.credentialType.rawValue)" }
            .joined(separator: ";")
    }

    private static func mask(_ key: String) -> String {
        guard key.count > 8 else { return "****" }
        return String(key.prefix(6)) + "..." + String(key.suffix(4))
    }
}

/// Cache for `SharedVendorKeySection` snapshots, keyed by instance and
/// invalidated by credential revision (`authRevision` bumps on every
/// credential write), by instance-list fingerprint, and by a short TTL
/// backstop for credential changes that bump neither (Keychain iCloud sync).
private final class SharedVendorKeySnapshotCache: @unchecked Sendable {
    static let shared = SharedVendorKeySnapshotCache()
    private static let ttl: TimeInterval = 15

    private let lock = NSLock()
    private var entries: [String: (value: SharedVendorKeySection.Snapshot,
                                    revision: UInt, fingerprint: String, at: Date)] = [:]

    private init() {}

    func value(for instanceId: String, revision: UInt, fingerprint: String,
               probe: () -> SharedVendorKeySection.Snapshot) -> SharedVendorKeySection.Snapshot {
        let now = Date()
        lock.lock()
        if let e = entries[instanceId], e.revision == revision, e.fingerprint == fingerprint,
           now.timeIntervalSince(e.at) < Self.ttl {
            lock.unlock()
            return e.value
        }
        lock.unlock()

        let fresh = probe()

        lock.lock()
        entries[instanceId] = (fresh, revision, fingerprint, now)
        lock.unlock()
        return fresh
    }

    func invalidate(_ instanceId: String) {
        lock.lock()
        entries.removeValue(forKey: instanceId)
        lock.unlock()
    }
}
