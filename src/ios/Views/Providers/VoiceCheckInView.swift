import SwiftUI
import UIKit

// MARK: - Voice check-in  [batch19-B, batch20, batch21-C]
//
// One page controlling daily check-in for every configured voice service.
//
// Reality check: no vendor's DOCUMENTED API exposes daily check-in.
// FineVoice is the exception in practice [batch20]: the finevoice.ai
// website's own first-party hosts (aivoiceover/usage.fineshare.net) serve
// check-in, points, character balance and points→characters redemption,
// authenticated with the same Bearer token as its TTS API (verified by
// static analysis, pkc-reverse report). Minis calls those official hosts
// directly with the user's Keychain token — never a third-party proxy —
// and records the real result. They are undocumented site endpoints and
// may break when the site changes; failures surface the HTTP status and
// the site's own message so the cause is visible, not a bare "failed".
// Fish Audio only has the web claim/rewards page; the other vendors
// (ElevenLabs, MiniMax, Doubao, MiMo, Alibaba, Azure, Deepgram,
// iFlytek, OpenAI…) have no daily check-in at all.
//
// So this page NEVER fabricates a check-in:
//   • FineVoice — real in-app/automatic check-in via the site API above,
//     plus points / character queries and redemption (250 points →
//     10,000 characters per unit, confirmed before spending).
//   • Fish Audio — "manual check-in" opens the official rewards page
//     (labelled as such), and the automatic modes only REMIND (top
//     floating notice, tap to open the page). The recorded state is
//     "page opened today", never "checked in successfully", and a
//     reminder is never worded as a failure.
//   • Every other vendor — shown as "check-in not supported", switch and
//     button disabled, with the reason. No reminder for a page that does
//     not exist.
//
// Scheduling [batch21-C state machine]: at most TWO automatic attempts
// per interface per day — the first (first cold start, or the set time /
// first open after it) and, only if that failed (or a reminder went
// unacted-on) and the user has not since tried manually, ONE retry at
// the next cold start that same day. After that, no more automatic
// attempts and no more notices that day. Entering this page and
// foreground/background switches never retry; a foreground return can
// only make the day's FIRST scheduled attempt if the set time passed
// while the app was away. The attempt count is persisted BEFORE the
// request runs, so killing the app mid-request cannot reset the budget,
// and an in-flight guard plus same-account de-duplication stop parallel
// duplicates. Success / already-checked-in / page-opened ends the day
// silently. Results are stored as an outcome kind (+ credits / raw site
// error), never as pre-localized text, so the page always renders in the
// language currently selected in the app.

// BEGIN VoiceCheckInLogic
/// Pure scheduling decision, Foundation only so the standalone tests can
/// compile it directly.
enum VoiceCheckInLogic {
    enum Support: Equatable {
        /// A real official check-in API is registered for this vendor.
        case api
        /// No API; only the vendor's official rewards web page exists.
        case rewardsPage
        /// No check-in of any kind for this vendor.
        case unsupported
    }

    enum Mode: String, Codable, Equatable {
        case firstOpen
        case scheduled
    }

    enum Trigger: Equatable {
        case coldStart
        case foreground
        case timer
    }

    enum Action: Equatable {
        case none
        /// First automatic attempt today: perform the API check-in, or
        /// (rewards page) remind the user to open the official page.
        case attempt
        /// The one allowed retry: a previous attempt today failed / was
        /// not acted on, the user has not tried manually since, and this
        /// is a cold start.
        case retry
    }

    struct State: Equatable {
        var enabled = false
        var mode: Mode = .firstOpen
        /// Minutes after local midnight.
        var scheduledMinutes = 9 * 60
        /// Automatic attempts already made today (persisted before each
        /// request, so it survives the process being killed mid-flight).
        var attemptsToday = 0
        /// Checked in / already checked in / rewards page opened today.
        var doneToday = false
        /// An attempt today did not finish the check-in (API failure, or
        /// a reminder the user has not acted on).
        var failedToday = false
        /// The user already tried manually today (button tap or opening
        /// the rewards page), which cancels the automatic retry.
        var manualAttemptedToday = false
    }

    /// Hard cap on automatic attempts per interface per day.
    static let maxAttemptsPerDay = 2

    static func action(support: Support, state: State,
                       nowMinutes: Int, trigger: Trigger) -> Action {
        guard support != .unsupported, state.enabled, !state.doneToday else {
            return .none
        }
        guard state.attemptsToday < maxAttemptsPerDay else { return .none }

        if state.attemptsToday == 1 {
            // The single retry, and only on a cold start: foreground
            // returns, timers and page entries never retry.
            return trigger == .coldStart && state.failedToday
                && !state.manualAttemptedToday ? .retry : .none
        }

        // No automatic attempt yet today.
        switch state.mode {
        case .firstOpen:
            // "First open" means the day's first cold start. Foreground
            // returns and timers do not count.
            return trigger == .coldStart ? .attempt : .none
        case .scheduled:
            // Due at/after the set time. A first open (or foreground
            // return) after the set time catches up immediately; before
            // it, the timer is responsible. This is the FIRST attempt,
            // not a retry, so a foreground catch-up is allowed once.
            return nowMinutes >= state.scheduledMinutes ? .attempt : .none
        }
    }
}
// END VoiceCheckInLogic

/// A vendor with a REAL check-in endpoint. Returning a provider here is
/// the only way an automatic or manual action may record "checked in".
/// FineVoice registers its first-party site API [batch20]; every other
/// vendor stays nil.
protocol VoiceCheckInAPIProvider {
    /// Perform the check-in. Throw on failure (the error text is shown
    /// verbatim, so it must carry the HTTP status / site message).
    func performCheckIn(instance: ProviderInstance) async throws -> FineVoiceSiteAPI.CheckInResult
}

enum VoiceCheckInAPIRegistry {
    static func provider(for vendor: VoiceServiceVendorKind?) -> VoiceCheckInAPIProvider? {
        switch vendor {
        case .fineVoice: return FineVoiceCheckInProvider()
        default: return nil
        }
    }
}

/// FineVoice daily check-in through the finevoice.ai site API, using the
/// same Keychain token as FineVoice TTS (entered once). The site hosts
/// are fixed official domains — a user-edited TTS base URL never
/// redirects check-in traffic.
struct FineVoiceCheckInProvider: VoiceCheckInAPIProvider {
    func performCheckIn(instance: ProviderInstance) async throws -> FineVoiceSiteAPI.CheckInResult {
        guard let raw = ProviderKeychainHelper.loadAPIKey(instanceId: instance.id),
              !FineVoiceSiteAPI.normalizedToken(raw).isEmpty else {
            throw VoiceCatalogError.missingAPIKey(vendor: "FineVoice")
        }
        return try await FineVoiceSiteAPI.checkIn(token: raw,
                                                  providerId: instance.id)
    }
}

// MARK: - Manager

@MainActor
final class VoiceCheckInManager: ObservableObject {
    static let shared = VoiceCheckInManager()

    struct Entry: Codable, Equatable {
        var enabled = false
        var mode: VoiceCheckInLogic.Mode = .firstOpen
        var hour = 9
        var minute = 0
        // Legacy day markers (batch19/20). Still written so a downgrade
        // keeps working, and read as a fallback when migrating an entry
        // that predates the attempt counter below.
        var lastRemindedDay: String?
        var lastPageOpenedDay: String?
        var lastSucceededDay: String?
        var lastFailedDay: String?
        var lastRetriedDay: String?
        var lastResultText: String?
        var lastResultDay: String?
        // [batch21-C] Explicit state machine. All optional: entries
        // persisted by older builds must still decode (a decode failure
        // would silently reset every setting and attempt budget).
        /// Day the automatic attempt counter belongs to.
        var attemptDay: String?
        /// Automatic attempts made on `attemptDay` (max 2, incremented
        /// and persisted before the request runs).
        var attemptCount: Int?
        /// Day `outcome` describes.
        var outcomeDay: String?
        /// "succeeded" / "already" / "failed" / "reminded" / "pageOpened".
        /// Stored as a kind, not localized text, so the page re-renders
        /// in whatever language is selected when it is viewed.
        var outcome: String?
        var outcomeCredits: Int?
        /// Raw failure detail (HTTP status + the site's own message).
        var outcomeError: String?
        /// Day the user last tried manually; cancels the auto retry.
        var manualDay: String?
    }

    @Published private(set) var entries: [String: Entry] = [:]
    /// Instances with a check-in request currently running; the manual
    /// button disables and the scheduler skips these.
    @Published private(set) var inFlight: Set<String> = []

    private static let storageKey = "voice.checkIn.entries.v1"
    private var hasBecomeActive = false
    private var timer: Timer?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = decoded
        }
    }

    func entry(for instanceId: String) -> Entry { entries[instanceId] ?? Entry() }

    func update(_ entry: Entry, for instanceId: String) {
        entries[instanceId] = entry
        persist()
        // Settings changes only re-arm the timer; a catch-up attempt
        // waits for the next foreground / cold start / timer fire, so
        // editing the time never pops a notice over the settings page.
        scheduleTimer()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private func save(_ entry: Entry, for instanceId: String) {
        entries[instanceId] = entry
        persist()
    }

    // MARK: Derived day state

    func attemptsToday(_ e: Entry, today: String) -> Int {
        if e.attemptDay == today { return e.attemptCount ?? 0 }
        // Migration from batch19/20 markers.
        if e.lastRetriedDay == today { return 2 }
        if e.lastRemindedDay == today { return 1 }
        return 0
    }

    func isDoneToday(_ e: Entry, today: String) -> Bool {
        if e.lastSucceededDay == today || e.lastPageOpenedDay == today {
            return true
        }
        return e.outcomeDay == today
            && ["succeeded", "already", "pageOpened"].contains(e.outcome ?? "")
    }

    // MARK: Support classification

    func support(for instance: ProviderInstance) -> VoiceCheckInLogic.Support {
        let vendor = VoiceServiceVendorKind(instance: instance)
        if VoiceCheckInAPIRegistry.provider(for: vendor) != nil { return .api }
        if vendor?.rewardsURL != nil { return .rewardsPage }
        return .unsupported
    }

    /// Configured voice services, in the same order the Voice Services
    /// list shows them. Disabled/hidden services are not listed (and
    /// therefore never reminded about).
    func voiceInstances() -> [ProviderInstance] {
        let store = ProviderConfigStore.shared
        return store.shadowVoiceProviders().compactMap { store.instance(for: $0.instanceId) }
    }

    // MARK: Lifecycle

    /// Called on every scenePhase → .active. The first call in a process
    /// is the cold start; later calls are foreground returns. Entering
    /// the check-in page never calls this.
    func onAppBecameActive() {
        let trigger: VoiceCheckInLogic.Trigger = hasBecomeActive ? .foreground : .coldStart
        hasBecomeActive = true
        evaluate(trigger: trigger)
        scheduleTimer()
    }

    private func evaluate(trigger: VoiceCheckInLogic.Trigger) {
        let now = Date()
        let today = Self.dayString(now)
        let nowMinutes = Self.minutesAfterMidnight(now)
        var noticeIndex = 0
        // Two configured entries for the same account (same vendor +
        // same token, or the same rewards page) must not each spend an
        // attempt and pop a notice for one check-in.
        var seenAccounts = Set<String>()
        for instance in voiceInstances() {
            guard !inFlight.contains(instance.id) else { continue }
            let vendor = VoiceServiceVendorKind(instance: instance)
            let support = support(for: instance)
            var e = entry(for: instance.id)
            let attempts = attemptsToday(e, today: today)
            let done = isDoneToday(e, today: today)
            let state = VoiceCheckInLogic.State(
                enabled: e.enabled,
                mode: e.mode,
                scheduledMinutes: e.hour * 60 + e.minute,
                attemptsToday: attempts,
                doneToday: done,
                failedToday: attempts > 0 && !done,
                manualAttemptedToday: e.manualDay == today)
            let action = VoiceCheckInLogic.action(
                support: support, state: state,
                nowMinutes: nowMinutes, trigger: trigger)
            guard action != .none else { continue }

            let accountKey: String
            if support == .api {
                let token = ProviderKeychainHelper.loadAPIKey(instanceId: instance.id)
                    .map(FineVoiceSiteAPI.normalizedToken) ?? ""
                accountKey = "api:\(vendor?.displayName ?? instance.id):\(token)"
            } else {
                accountKey = "page:\(vendor?.rewardsURL?.absoluteString ?? instance.id)"
            }
            guard seenAccounts.insert(accountKey).inserted else { continue }

            // Spend the attempt and persist BEFORE any request/notice,
            // so a kill mid-flight cannot grant a fresh budget.
            e.attemptDay = today
            e.attemptCount = attempts + 1
            e.lastRemindedDay = today
            if action == .retry { e.lastRetriedDay = today }
            e.lastFailedDay = today
            save(e, for: instance.id)

            // Let the main page finish appearing on cold start, and
            // stagger multiple interfaces so each notice gets its full
            // 2 seconds instead of stacking.
            let delay = 0.8 + Double(noticeIndex) * 2.4
            noticeIndex += 1
            let name = displayName(for: instance)
            if let provider = VoiceCheckInAPIRegistry.provider(for: vendor) {
                Task { await performAPICheckIn(provider, instance: instance,
                                               name: name, isRetry: action == .retry,
                                               isManual: false, delay: delay) }
            } else if let url = vendor?.rewardsURL {
                recordOutcome(instanceId: instance.id, outcome: "reminded")
                let message = action == .retry
                    ? AppLocalized("\(name): today's check-in is still not done — tap to open the official rewards page and check in manually.",
                                   comment: "Check-in cold-start retry reminder")
                    : AppLocalized("\(name): time for today's check-in — tap to open the official rewards page.",
                                   comment: "Check-in reminder; no check-in API")
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MinisToast.showTop(message, duration: 2, systemImage: "gift.fill") {
                        self?.markPageOpened(instanceId: instance.id)
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }

    /// Run one real API check-in (automatic attempt/retry, or the manual
    /// button). Automatic callers have already spent and persisted the
    /// attempt; a manual tap records `manualDay` (cancelling today's
    /// automatic retry) but does not consume the automatic budget.
    func performAPICheckIn(_ provider: VoiceCheckInAPIProvider,
                           instance: ProviderInstance, name: String,
                           isRetry: Bool, isManual: Bool, delay: Double) async {
        guard !inFlight.contains(instance.id) else { return }
        inFlight.insert(instance.id)
        defer { inFlight.remove(instance.id) }
        if isManual {
            var e = entry(for: instance.id)
            e.manualDay = Self.dayString(Date())
            save(e, for: instance.id)
        }
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
        do {
            let result = try await provider.performCheckIn(instance: instance)
            let today = Self.dayString(Date())
            var e = entry(for: instance.id)
            e.lastSucceededDay = today
            e.lastFailedDay = nil
            e.outcomeDay = today
            e.outcome = result.alreadyCheckedIn ? "already" : "succeeded"
            e.outcomeCredits = result.acquiredCredits
            e.outcomeError = nil
            save(e, for: instance.id)
            // Already checked in needs no action: only the manual tap
            // that discovered it gets feedback, an automatic attempt
            // stays silent. A fresh success is announced once.
            if isManual || !result.alreadyCheckedIn {
                let summary = result.alreadyCheckedIn
                    ? AppLocalized("Already checked in today",
                                   comment: "FineVoice check-in: already done today")
                    : result.acquiredCredits.map {
                        AppLocalized("Checked in, +\($0) points",
                                     comment: "FineVoice check-in success with points granted")
                      } ?? AppLocalized("Checked in",
                                        comment: "FineVoice check-in success")
                MinisToast.showTop(
                    AppLocalized("\(name): \(summary)",
                                 comment: "Real API check-in success notice"),
                    duration: 2, systemImage: "checkmark.circle.fill")
            }
        } catch {
            let detail = voiceCatalogErrorMessage(error)
            let today = Self.dayString(Date())
            var e = entry(for: instance.id)
            e.lastFailedDay = today
            e.outcomeDay = today
            e.outcome = "failed"
            e.outcomeCredits = nil
            e.outcomeError = detail
            save(e, for: instance.id)
            // One notice per attempt, carrying the HTTP status and the
            // site's own message so the failure is diagnosable. The
            // state machine guarantees this cannot repeat all day.
            MinisToast.showTop(
                AppLocalized("\(name): check-in failed — \(detail)",
                             comment: "Real API check-in failure notice with detail"),
                duration: 2, systemImage: "exclamationmark.triangle.fill")
            _ = isRetry
        }
    }

    /// The user opened the official rewards page (manual button or notice
    /// tap). Recorded as exactly that — never as a successful check-in —
    /// and it ends today's automatic attempts.
    func markPageOpened(instanceId: String) {
        let today = Self.dayString(Date())
        var e = entry(for: instanceId)
        e.lastPageOpenedDay = today
        e.lastFailedDay = nil
        e.manualDay = today
        e.outcomeDay = today
        e.outcome = "pageOpened"
        e.outcomeCredits = nil
        e.outcomeError = nil
        save(e, for: instanceId)
    }

    private func recordOutcome(instanceId: String, outcome: String) {
        var e = entry(for: instanceId)
        e.outcomeDay = Self.dayString(Date())
        e.outcome = outcome
        e.outcomeCredits = nil
        e.outcomeError = nil
        save(e, for: instanceId)
    }

    func displayName(for instance: ProviderInstance) -> String {
        VoiceServiceVendorKind(instance: instance)?.displayName ?? instance.label
    }

    // MARK: Timer

    /// Arm one timer for the next scheduled time among enabled entries
    /// (today if still ahead and no attempt was made, otherwise
    /// tomorrow). Firing re-evaluates; the logic decides who is due.
    private func scheduleTimer() {
        timer?.invalidate()
        timer = nil
        let calendar = Calendar.current
        let now = Date()
        let today = Self.dayString(now)
        var next: Date?
        for instance in voiceInstances() {
            let e = entry(for: instance.id)
            guard e.enabled, e.mode == .scheduled,
                  support(for: instance) != .unsupported else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: now)
            comps.hour = e.hour
            comps.minute = e.minute
            comps.second = 0
            guard var fire = calendar.date(from: comps) else { continue }
            // A retry is a cold-start event, never a timer event: once
            // today's attempt is spent, the next timer is tomorrow's.
            if fire <= now || attemptsToday(e, today: today) > 0
                || isDoneToday(e, today: today) {
                fire = calendar.date(byAdding: .day, value: 1, to: fire) ?? fire
            }
            if next == nil || fire < next! { next = fire }
        }
        guard let next else { return }
        let t = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.evaluate(trigger: .timer)
                self?.scheduleTimer()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Day helpers

    static func dayString(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func minutesAfterMidnight(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

// MARK: - Page

struct VoiceCheckInView: View {
    @ObservedObject private var store = ProviderConfigStore.shared
    @ObservedObject private var manager = VoiceCheckInManager.shared
    @State private var rewardsURL: URL?

    var body: some View {
        List {
            Section {
                Text(AppLocalized("FineVoice checks in for real through the finevoice.ai site API with the same token as its voice service, and can query points/characters and redeem points for characters below. For vendors with only an official rewards page, automatic check-in means a reminder at the chosen time — tap it (or the button below) to open that page and check in there. Vendors without any check-in are marked as not supported.",
                                  comment: "Check-in page honesty note"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            let instances = manager.voiceInstances()
            if instances.isEmpty {
                Section {
                    Text(AppLocalized("No voice services configured yet. Add one under Voice Services first.",
                                      comment: "Check-in page empty state"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(instances, id: \.id) { instance in
                checkInSection(instance)
            }
        }
        .navigationTitle(AppLocalized("Auto Check-in", comment: "Check-in page title"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $rewardsURL) { url in
            MinisLinkPreviewView(url: url, browserPool: nil)
        }
    }

    @ViewBuilder
    private func checkInSection(_ instance: ProviderInstance) -> some View {
        let vendor = VoiceServiceVendorKind(instance: instance)
        let support = manager.support(for: instance)
        let entry = manager.entry(for: instance.id)
        Section {
            statusRow(instance: instance, vendor: vendor, support: support, entry: entry)
            Toggle(isOn: binding(instance.id, \.enabled)) {
                Text(AppLocalized("Automatic check-in", comment: "Check-in enable toggle"))
            }
            .disabled(support == .unsupported)

            if support != .unsupported {
                Picker(selection: binding(instance.id, \.mode)) {
                    Text(AppLocalized("On first open", comment: "Check-in mode: first open"))
                        .tag(VoiceCheckInLogic.Mode.firstOpen)
                    Text(AppLocalized("At a set time", comment: "Check-in mode: scheduled"))
                        .tag(VoiceCheckInLogic.Mode.scheduled)
                } label: {
                    Text(AppLocalized("When", comment: "Check-in mode picker label"))
                }
                .disabled(!entry.enabled)

                if entry.mode == .scheduled {
                    DatePicker(selection: timeBinding(instance.id),
                               displayedComponents: .hourAndMinute) {
                        Text(AppLocalized("Time", comment: "Check-in scheduled time label"))
                    }
                    .disabled(!entry.enabled)
                }
            }

            manualButton(instance: instance, vendor: vendor, support: support)
            if vendor == .fineVoice {
                FineVoiceAccountRows(instance: instance)
            }
        } header: {
            Text(manager.displayName(for: instance))
        } footer: {
            Text(footerText(vendor: vendor, support: support, entry: entry))
        }
    }

    /// Rendered from the stored outcome kind at view time, so the line
    /// always follows the app's currently selected language. The only
    /// non-localized part is the site's own raw error message.
    private func statusRow(instance: ProviderInstance,
                           vendor: VoiceServiceVendorKind?,
                           support: VoiceCheckInLogic.Support,
                           entry: VoiceCheckInManager.Entry) -> some View {
        let today = VoiceCheckInManager.dayString(Date())
        let text: String
        let icon: String
        switch support {
        case .unsupported:
            text = AppLocalized("Check-in not supported — this vendor has no official check-in or rewards page",
                                comment: "Check-in unsupported status")
            icon = "nosign"
        case .api, .rewardsPage:
            let attempts = manager.attemptsToday(entry, today: today)
            if entry.outcomeDay == today, entry.outcome == "already" {
                text = AppLocalized("Already checked in today",
                                    comment: "FineVoice check-in: already done today")
                icon = "checkmark.circle.fill"
            } else if manager.isDoneToday(entry, today: today),
                      entry.lastPageOpenedDay == today {
                text = AppLocalized("Official rewards page opened today — result is whatever the official site shows",
                                    comment: "Check-in page-opened status")
                icon = "arrow.up.right.circle"
            } else if manager.isDoneToday(entry, today: today) {
                if let credits = entry.outcomeDay == today ? entry.outcomeCredits : nil {
                    text = AppLocalized("Checked in today, +\(credits) points",
                                        comment: "Check-in done status with points")
                } else {
                    text = AppLocalized("Checked in today", comment: "Check-in done status")
                }
                icon = "checkmark.circle.fill"
            } else if entry.outcomeDay == today, entry.outcome == "failed" {
                var line = attempts >= VoiceCheckInLogic.maxAttemptsPerDay
                    ? AppLocalized("Check-in failed — automatic check-in will not try again today; please check in manually",
                                   comment: "Check-in failed, automatic budget spent")
                    : AppLocalized("Check-in failed — please check in manually",
                                   comment: "Check-in status after API failure")
                if let detail = entry.outcomeError, !detail.isEmpty {
                    line += "\n" + detail
                }
                text = line
                icon = "exclamationmark.circle"
            } else if entry.outcomeDay == today, entry.outcome == "reminded" {
                text = AppLocalized("Reminder sent — waiting for manual check-in on the official page",
                                    comment: "Check-in status after reminder")
                icon = "bell.circle"
            } else if attempts > 0 {
                text = AppLocalized("Not checked in yet today — please check in manually; Minis will remind once more at the next cold start",
                                    comment: "Check-in pending manual status")
                icon = "exclamationmark.circle"
            } else {
                text = support == .api
                    ? AppLocalized("Not checked in yet today", comment: "Check-in pending status")
                    : AppLocalized("Not opened yet today — check-in happens on the official rewards page",
                                   comment: "Check-in pending page status")
                icon = "clock"
            }
        }
        return Label {
            Text(text).font(.footnote).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: icon).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func manualButton(instance: ProviderInstance,
                              vendor: VoiceServiceVendorKind?,
                              support: VoiceCheckInLogic.Support) -> some View {
        switch support {
        case .rewardsPage:
            Button {
                if let url = vendor?.rewardsURL {
                    manager.markPageOpened(instanceId: instance.id)
                    rewardsURL = url
                }
            } label: {
                Label(AppLocalized("Open Official Check-in / Rewards Page",
                                   comment: "Manual check-in button opens official page"),
                      systemImage: "gift.fill")
            }
        case .api:
            let busy = manager.inFlight.contains(instance.id)
            Button {
                if let provider = VoiceCheckInAPIRegistry.provider(for: vendor) {
                    let name = manager.displayName(for: instance)
                    Task {
                        await manager.performAPICheckIn(
                            provider, instance: instance, name: name,
                            isRetry: false, isManual: true, delay: 0)
                    }
                }
            } label: {
                Label(busy
                      ? AppLocalized("Checking In…", comment: "Manual check-in in progress")
                      : AppLocalized("Check In Now", comment: "Manual API check-in button"),
                      systemImage: "gift.fill")
            }
            .disabled(busy)
        case .unsupported:
            Button {} label: {
                Label(AppLocalized("Check-in Not Supported",
                                   comment: "Manual check-in button, unsupported vendor"),
                      systemImage: "nosign")
            }
            .disabled(true)
        }
    }

    private func footerText(vendor: VoiceServiceVendorKind?,
                            support: VoiceCheckInLogic.Support,
                            entry: VoiceCheckInManager.Entry) -> String {
        switch support {
        case .unsupported:
            return AppLocalized("This vendor offers no daily check-in, points or rewards programme through an official API or page, so there is nothing to automate here.",
                                comment: "Check-in unsupported footer")
        case .rewardsPage:
            let base = AppLocalized("No official check-in API: the automatic modes only remind you, and the button opens the official rewards page where you sign in and check in. Minis never reports a check-in result it cannot verify.",
                                    comment: "Check-in rewards-page footer")
            if !entry.enabled { return base }
            return base + " " + (entry.mode == .firstOpen
                ? AppLocalized("Reminder: at the first open of the day.",
                               comment: "Check-in first-open footer")
                : AppLocalized("Reminder: at the set time, or at the first open after it if the app was closed.",
                               comment: "Check-in scheduled footer"))
        case .api:
            return AppLocalized("Checks in through the vendor's own site API with the same token as the voice service (entered once) and reports the real result. Undocumented site endpoints may change; failures show the site's message.",
                                comment: "Check-in API footer")
        }
    }

    // MARK: Bindings

    private func binding<T>(_ instanceId: String,
                            _ keyPath: WritableKeyPath<VoiceCheckInManager.Entry, T>) -> Binding<T> {
        Binding(
            get: { manager.entry(for: instanceId)[keyPath: keyPath] },
            set: { newValue in
                var e = manager.entry(for: instanceId)
                e[keyPath: keyPath] = newValue
                manager.update(e, for: instanceId)
            })
    }

    private func timeBinding(_ instanceId: String) -> Binding<Date> {
        Binding(
            get: {
                let e = manager.entry(for: instanceId)
                return Calendar.current.date(
                    bySettingHour: e.hour, minute: e.minute, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                var e = manager.entry(for: instanceId)
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                e.hour = c.hour ?? 9
                e.minute = c.minute ?? 0
                manager.update(e, for: instanceId)
            })
    }
}

// MARK: - FineVoice points / characters / redemption  [batch20, batch21-C]

/// Query points, query character balance, and redeem points for
/// characters (250 points → 10,000 characters per unit, the one
/// confirmed tier) through the finevoice.ai site API, with the same
/// Keychain token as FineVoice TTS. Redemption always confirms first,
/// spelling out the spend and the credit.
///
/// [batch21-C] Entering this page must not pop an error alert or look
/// like a check-in retry: the automatic query on appear is throttled
/// (once per 10 minutes per instance, cached across page visits) and
/// its failure is an inline line, never an alert. Only the explicit
/// buttons query on demand, and their failures are inline too.
private struct FineVoiceAccountRows: View {
    let instance: ProviderInstance
    @State private var points: Int?
    @State private var usage: FineVoiceSiteAPI.CharacterUsage?
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var redeemCount = 1
    @State private var confirmingRedeem = false

    /// Process-wide throttle + cache for the on-appear query, so
    /// navigating in and out (or background/foreground) does not
    /// re-query — and cannot re-alert — every time.
    @MainActor private static var autoQueryCache: [String: (at: Date, points: Int?,
                                                 usage: FineVoiceSiteAPI.CharacterUsage?)] = [:]

    private var token: String? {
        guard let raw = ProviderKeychainHelper.loadAPIKey(instanceId: instance.id) else {
            return nil
        }
        let normalized = FineVoiceSiteAPI.normalizedToken(raw)
        return normalized.isEmpty ? nil : normalized
    }

    var body: some View {
        Group {
            if let points {
                HStack {
                    Text(AppLocalized("Points", comment: "FineVoice points row"))
                    Spacer()
                    Text("\(points)").foregroundStyle(.secondary)
                }
            }
            if let usage {
                HStack {
                    Text(AppLocalized("Characters", comment: "FineVoice character balance row"))
                    Spacer()
                    Text(AppLocalized("\(usage.available) left of \(usage.total)",
                                      comment: "FineVoice character balance value"))
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                Task { await refresh(automatic: false) }
            } label: {
                Label(AppLocalized("Query Points & Characters",
                                   comment: "FineVoice query points and characters button"),
                      systemImage: "arrow.clockwise")
            }
            .disabled(busy || token == nil)

            Stepper(value: $redeemCount, in: 1...20) {
                Text(AppLocalized("Redeem \(redeemCount) × 10,000 characters",
                                  comment: "FineVoice redemption count stepper"))
            }
            .disabled(busy || token == nil)
            Button {
                confirmingRedeem = true
            } label: {
                Label(AppLocalized("Redeem Characters (\(redeemCount * FineVoiceSiteAPI.redemptionPointsPerUnit) points → \(redeemCount * FineVoiceSiteAPI.redemptionCharsPerUnit) characters)",
                                   comment: "FineVoice redeem button with cost and credit"),
                      systemImage: "arrow.left.arrow.right")
            }
            .disabled(busy || token == nil)
            if token == nil {
                Text(AppLocalized("Add the FineVoice token in the voice service first — check-in, points and redemption share it with text-to-speech.",
                                  comment: "FineVoice account rows need token note"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .confirmationDialog(
            AppLocalized("Spend \(redeemCount * FineVoiceSiteAPI.redemptionPointsPerUnit) points for \(redeemCount * FineVoiceSiteAPI.redemptionCharsPerUnit) characters?",
                         comment: "FineVoice redemption confirmation title"),
            isPresented: $confirmingRedeem, titleVisibility: .visible) {
            Button(AppLocalized("Redeem", comment: "Confirm FineVoice redemption")) {
                Task { await redeem() }
            }
            Button(AppLocalized("Cancel", comment: "Cancel FineVoice redemption"),
                   role: .cancel) {}
        } message: {
            Text(AppLocalized("This deducts points from your FineVoice account immediately and cannot be undone.",
                              comment: "FineVoice redemption confirmation message"))
        }
        .task { await refresh(automatic: true) }
    }

    @MainActor private func refresh(automatic: Bool) async {
        guard let token, !busy else { return }
        if automatic {
            if let cached = Self.autoQueryCache[instance.id] {
                if points == nil { points = cached.points }
                if usage == nil { usage = cached.usage }
                if Date().timeIntervalSince(cached.at) < 600 { return }
            }
            // Stamp before querying: a failure also throttles, so
            // re-entering the page cannot loop the error.
            Self.autoQueryCache[instance.id] = (at: Date(), points: points, usage: usage)
        }
        busy = true
        defer { busy = false }
        do {
            async let pointsTask = FineVoiceSiteAPI.credits(token: token,
                                                            providerId: instance.id)
            async let usageTask = FineVoiceSiteAPI.characterUsage(token: token,
                                                                  providerId: instance.id)
            points = try await pointsTask
            usage = try await usageTask
            errorMessage = nil
            Self.autoQueryCache[instance.id] = (at: Date(), points: points, usage: usage)
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }

    @MainActor private func redeem() async {
        guard let token, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await FineVoiceSiteAPI.redeemCharacters(
                token: token, count: redeemCount, providerId: instance.id)
            if let available = result.availableCredits { points = available }
            errorMessage = nil
            MinisToast.showTop(
                AppLocalized("FineVoice: redeemed \(redeemCount * FineVoiceSiteAPI.redemptionCharsPerUnit) characters.",
                             comment: "FineVoice redemption success notice"),
                duration: 2, systemImage: "checkmark.circle.fill")
            await refreshAfterRedeem(token: token)
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }

    @MainActor private func refreshAfterRedeem(token: String) async {
        // busy is held by redeem(); refresh directly without the guard.
        if let p = try? await FineVoiceSiteAPI.credits(token: token,
                                                       providerId: instance.id) {
            points = p
        }
        if let u = try? await FineVoiceSiteAPI.characterUsage(token: token,
                                                              providerId: instance.id) {
            usage = u
        }
        Self.autoQueryCache[instance.id] = (at: Date(), points: points, usage: usage)
    }
}
