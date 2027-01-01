import SwiftUI
import UIKit

// MARK: - Voice check-in  [batch19-B]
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
// may break when the site changes; failures surface the site's message.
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
//     "page opened today", never "checked in successfully".
//   • Every other vendor — shown as "check-in not supported", switch and
//     button disabled, with the reason. No reminder for a page that does
//     not exist.
//   • If a vendor ever ships a real check-in API, register it in
//     `VoiceCheckInAPIProvider` below: the scheduler then performs a real
//     check-in, records real success/failure, and the cold-start retry
//     applies to that. Until then the registry is empty on purpose.
//
// Scheduling, per interface: off / on-first-open / at a set time. A set
// time already past at first open (or on returning to the foreground)
// triggers the reminder immediately (catch-up). Results appear as a small
// translucent capsule near the top of the main page for 2 seconds. If a
// reminder/check-in failed and the user still has not checked in manually
// that day, the NEXT cold start that day retries/reminds exactly once
// more, with a notice saying so.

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
        /// A previous attempt today failed / was not acted on, the user
        /// has not checked in manually, and this cold start has not yet
        /// used its one retry.
        case retry
    }

    struct State: Equatable {
        var enabled = false
        var mode: Mode = .firstOpen
        /// Minutes after local midnight.
        var scheduledMinutes = 9 * 60
        var remindedToday = false
        var pageOpenedToday = false
        var succeededToday = false
        var failedToday = false
        var retriedToday = false
    }

    static func action(support: Support, state: State,
                       nowMinutes: Int, trigger: Trigger) -> Action {
        guard support != .unsupported, state.enabled else { return .none }
        // Done for today, one way or the other.
        guard !state.succeededToday, !state.pageOpenedToday else { return .none }

        // Cold-start retry: an earlier attempt today failed (API) or was
        // reminded but never acted on (rewards page), the user has not
        // since checked in manually, and the one retry is still unused.
        // This takes precedence over a fresh attempt so a day never gets
        // two first attempts plus a retry.
        if trigger == .coldStart, state.failedToday, !state.retriedToday {
            return .retry
        }
        guard !state.remindedToday else { return .none }

        switch state.mode {
        case .firstOpen:
            // "First open" means the day's first cold start. Foreground
            // returns and timers do not count.
            return trigger == .coldStart ? .attempt : .none
        case .scheduled:
            // Due at/after the set time. A first open (or foreground
            // return) after the set time catches up immediately; before
            // it, the timer is responsible.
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
    /// Perform the check-in. Throw on failure; return a short
    /// already-localized result summary on success.
    func performCheckIn(instance: ProviderInstance) async throws -> String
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
/// same Keychain token as FineVoice TTS (entered once).
struct FineVoiceCheckInProvider: VoiceCheckInAPIProvider {
    func performCheckIn(instance: ProviderInstance) async throws -> String {
        guard let token = ProviderKeychainHelper.loadAPIKey(instanceId: instance.id),
              !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VoiceCatalogError.missingAPIKey(vendor: "FineVoice")
        }
        let result = try await FineVoiceSiteAPI.checkIn(token: token,
                                                        providerId: instance.id)
        if result.alreadyCheckedIn {
            return AppLocalized("Already checked in today",
                                comment: "FineVoice check-in: already done today")
        }
        if let credits = result.acquiredCredits {
            return AppLocalized("Checked in, +\(credits) points",
                                comment: "FineVoice check-in success with points granted")
        }
        return AppLocalized("Checked in", comment: "FineVoice check-in success")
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
        var lastRemindedDay: String?
        var lastPageOpenedDay: String?
        var lastSucceededDay: String?
        var lastFailedDay: String?
        var lastRetriedDay: String?
        /// Last result line shown on the page (already localized when set;
        /// kept for the day it describes).
        var lastResultText: String?
        var lastResultDay: String?
    }

    @Published private(set) var entries: [String: Entry] = [:]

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
        // Settings changes only re-arm the timer; a catch-up reminder
        // waits for the next foreground / cold start / timer fire, so
        // editing the time never pops a notice over the settings page.
        scheduleTimer()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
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
    /// is the cold start; later calls are foreground returns.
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
        for instance in voiceInstances() {
            let support = support(for: instance)
            var e = entry(for: instance.id)
            let state = VoiceCheckInLogic.State(
                enabled: e.enabled,
                mode: e.mode,
                scheduledMinutes: e.hour * 60 + e.minute,
                remindedToday: e.lastRemindedDay == today,
                pageOpenedToday: e.lastPageOpenedDay == today,
                succeededToday: e.lastSucceededDay == today,
                failedToday: e.lastFailedDay == today,
                retriedToday: e.lastRetriedDay == today)
            let action = VoiceCheckInLogic.action(
                support: support, state: state,
                nowMinutes: nowMinutes, trigger: trigger)
            guard action != .none else { continue }

            let name = displayName(for: instance)
            if action == .retry { e.lastRetriedDay = today }
            e.lastRemindedDay = today
            // Until the user acts (opens the page / a real API succeeds),
            // today counts as not-yet-checked-in: this is what arms the
            // one cold-start retry and the "please check in manually"
            // wording. It is cleared by markPageOpened / API success.
            e.lastFailedDay = today
            entries[instance.id] = e
            persist()

            // Let the main page finish appearing on cold start, and
            // stagger multiple interfaces so each notice gets its full
            // 2 seconds instead of stacking.
            let delay = 0.8 + Double(noticeIndex) * 2.4
            noticeIndex += 1
            if let provider = VoiceCheckInAPIRegistry.provider(
                for: VoiceServiceVendorKind(instance: instance)) {
                Task { await performAPICheckIn(provider, instance: instance,
                                               name: name, isRetry: action == .retry,
                                               delay: delay) }
            } else if let url = VoiceServiceVendorKind(instance: instance)?.rewardsURL {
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
                setResult(instanceId: instance.id,
                          text: AppLocalized("Reminder sent — waiting for manual check-in on the official page",
                                             comment: "Check-in status after reminder"))
            }
        }
    }

    func performAPICheckIn(_ provider: VoiceCheckInAPIProvider,
                                   instance: ProviderInstance, name: String,
                                   isRetry: Bool, delay: Double) async {
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
        do {
            let summary = try await provider.performCheckIn(instance: instance)
            var e = entry(for: instance.id)
            e.lastSucceededDay = Self.dayString(Date())
            e.lastFailedDay = nil
            entries[instance.id] = e
            persist()
            setResult(instanceId: instance.id, text: summary)
            MinisToast.showTop(
                AppLocalized("\(name): checked in. \(summary)",
                             comment: "Real API check-in success notice"),
                duration: 2, systemImage: "checkmark.circle.fill")
        } catch {
            setResult(instanceId: instance.id,
                      text: AppLocalized("Check-in failed — please check in manually",
                                         comment: "Check-in status after API failure"))
            MinisToast.showTop(
                AppLocalized("\(name): check-in failed — please check in manually.",
                             comment: "Real API check-in failure notice"),
                duration: 2, systemImage: "exclamationmark.triangle.fill")
            _ = isRetry
        }
    }

    /// The user opened the official rewards page (manual button or notice
    /// tap). Recorded as exactly that — never as a successful check-in.
    func markPageOpened(instanceId: String) {
        var e = entry(for: instanceId)
        e.lastPageOpenedDay = Self.dayString(Date())
        e.lastFailedDay = nil
        entries[instanceId] = e
        persist()
        setResult(instanceId: instanceId,
                  text: AppLocalized("Official rewards page opened today — the result is whatever the official site shows",
                                     comment: "Check-in status after opening rewards page"))
    }

    private func setResult(instanceId: String, text: String) {
        var e = entry(for: instanceId)
        e.lastResultText = text
        e.lastResultDay = Self.dayString(Date())
        entries[instanceId] = e
        persist()
    }

    func displayName(for instance: ProviderInstance) -> String {
        VoiceServiceVendorKind(instance: instance)?.displayName ?? instance.label
    }

    // MARK: Timer

    /// Arm one timer for the next scheduled time among enabled entries
    /// (today if still ahead, otherwise tomorrow). Firing re-evaluates;
    /// the logic decides who is actually due.
    private func scheduleTimer() {
        timer?.invalidate()
        timer = nil
        let calendar = Calendar.current
        let now = Date()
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
            if fire <= now { fire = calendar.date(byAdding: .day, value: 1, to: fire) ?? fire }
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
            if entry.lastSucceededDay == today {
                text = entry.lastResultText
                    ?? AppLocalized("Checked in today", comment: "Check-in done status")
                icon = "checkmark.circle.fill"
            } else if entry.lastPageOpenedDay == today {
                text = AppLocalized("Official rewards page opened today — result is whatever the official site shows",
                                    comment: "Check-in page-opened status")
                icon = "arrow.up.right.circle"
            } else if entry.lastFailedDay == today {
                text = AppLocalized("Not checked in yet today — please check in manually; Minis will remind once more at the next cold start",
                                    comment: "Check-in pending manual status")
                icon = "exclamationmark.circle"
            } else if entry.lastResultDay == today, let result = entry.lastResultText {
                text = result
                icon = "info.circle"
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
            Button {
                // A registered real API provider performs the check-in;
                // see VoiceCheckInAPIRegistry. (Unreachable today.)
                if let provider = VoiceCheckInAPIRegistry.provider(for: vendor) {
                    let name = manager.displayName(for: instance)
                    Task {
                        await manager.performAPICheckIn(
                            provider, instance: instance, name: name,
                            isRetry: false, delay: 0)
                    }
                }
            } label: {
                Label(AppLocalized("Check In Now", comment: "Manual API check-in button"),
                      systemImage: "gift.fill")
            }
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

// MARK: - FineVoice points / characters / redemption  [batch20]

/// Query points, query character balance, and redeem points for
/// characters (250 points → 10,000 characters per unit, the one
/// confirmed tier) through the finevoice.ai site API, with the same
/// Keychain token as FineVoice TTS. Redemption always confirms first,
/// spelling out the spend and the credit.
private struct FineVoiceAccountRows: View {
    let instance: ProviderInstance
    @State private var points: Int?
    @State private var usage: FineVoiceSiteAPI.CharacterUsage?
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var redeemCount = 1
    @State private var confirmingRedeem = false

    private var token: String? {
        guard let raw = ProviderKeychainHelper.loadAPIKey(instanceId: instance.id) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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
                Task { await refresh() }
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
        .alert(AppLocalized("Error", comment: "FineVoice account error title"),
               isPresented: Binding(get: { errorMessage != nil },
                                    set: { if !$0 { errorMessage = nil } })) {
            Button(AppLocalized("OK", comment: "Dismiss FineVoice account error")) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .task { await refresh() }
    }

    private func refresh() async {
        guard let token, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            async let pointsTask = FineVoiceSiteAPI.credits(token: token,
                                                            providerId: instance.id)
            async let usageTask = FineVoiceSiteAPI.characterUsage(token: token,
                                                                  providerId: instance.id)
            points = try await pointsTask
            usage = try await usageTask
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }

    private func redeem() async {
        guard let token, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await FineVoiceSiteAPI.redeemCharacters(
                token: token, count: redeemCount, providerId: instance.id)
            if let available = result.availableCredits { points = available }
            MinisToast.showTop(
                AppLocalized("FineVoice: redeemed \(redeemCount * FineVoiceSiteAPI.redemptionCharsPerUnit) characters.",
                             comment: "FineVoice redemption success notice"),
                duration: 2, systemImage: "checkmark.circle.fill")
            await refreshAfterRedeem(token: token)
        } catch {
            errorMessage = voiceCatalogErrorMessage(error)
        }
    }

    private func refreshAfterRedeem(token: String) async {
        // busy is held by redeem(); refresh directly without the guard.
        if let p = try? await FineVoiceSiteAPI.credits(token: token,
                                                       providerId: instance.id) {
            points = p
        }
        if let u = try? await FineVoiceSiteAPI.characterUsage(token: token,
                                                              providerId: instance.id) {
            usage = u
        }
    }
}
