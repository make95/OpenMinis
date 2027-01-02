//
//  UpdateChecker.swift
//  Minis - shared platform shims (Shared/Platform)
//
//  [batch21-D] In-app update check against the GitHub Releases of the
//  iOS 15.4 port (make95/OpenMinis).
//
//  Version scheme: the display version is 1.16-1, then 1.16-2, ...
//  [batch22-D] CFBundleShortVersionString itself carries the full
//  "1.16-N" (so third-party tools match Settings > About), while
//  CFBundleVersion is the plain revision N. The single source of truth is
//  Configs/Version.xcconfig (MINIS_MARKETING_VERSION /
//  MINIS_BUILD_NUMBER), which feeds MARKETING_VERSION /
//  CURRENT_PROJECT_VERSION for every shipping target and is also read by
//  the CI workflow to name the IPA, the Release tag and the title. The
//  running app therefore derives its version from its own Info.plist
//  and never hardcodes it.
//
//  Release tags carry the display version (ios15.4-v1.16-2-b<run>), and
//  the checker extracts the first 1.16-N-shaped version it finds in the
//  tag, the release name or an asset name. Older releases (ios15.4-b121
//  and friends) contain no such version; those are treated as "no
//  update", never as a newer version, so a build from before this scheme
//  cannot trigger a false prompt.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Version

/// A `1.16-2`-shaped version: marketing components plus the `-N` revision
/// that increments every release of the iOS 15.4 port.
struct MinisDisplayVersion: Comparable, Equatable, CustomStringConvertible {
    var components: [Int]   // e.g. [1, 16]
    var revision: Int       // the N in 1.16-N

    var description: String {
        components.map(String.init).joined(separator: ".") + "-\(revision)"
    }

    static func < (lhs: MinisDisplayVersion, rhs: MinisDisplayVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for i in 0..<count {
            let l = i < lhs.components.count ? lhs.components[i] : 0
            let r = i < rhs.components.count ? rhs.components[i] : 0
            if l != r { return l < r }
        }
        return lhs.revision < rhs.revision
    }

    /// The running app's version, from Info.plist. [batch22-D]
    /// CFBundleShortVersionString is the full "1.16-2" and parses
    /// directly; the legacy batch21 form ("1.16" + CFBundleVersion "1")
    /// still resolves to 1.16-1 via the fallback below, so a running
    /// 1.16-1 sees the 1.16-2 Release tag as a newer version.
    static var current: MinisDisplayVersion {
        let info = Bundle.main.infoDictionary
        let marketing = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        // Tolerate a marketing version that already carries the revision.
        if let parsed = parse(marketing) { return parsed }
        let parts = marketing.split(separator: ".").compactMap { Int($0) }
        return MinisDisplayVersion(components: parts.isEmpty ? [1, 0] : parts,
                                   revision: Int(build) ?? 1)
    }

    /// First `x.y-N` (or `x.y.z-N`) version found anywhere in `text`
    /// (a Release tag, title or asset name), or nil when the text carries
    /// no version in this scheme — e.g. the legacy `ios15.4-b121` tags.
    static func parse(_ text: String) -> MinisDisplayVersion? {
        // The revision must be a plain integer right after the hyphen, and
        // the marketing part must not be preceded by a digit or a dot, so
        // "ios15.4-b121" (no hyphen-number after 15.4) and dates like
        // "2027-01-02" never match.
        let pattern = #"(?<![0-9.])(\d+)\.(\d+)(?:\.(\d+))?-(\d+)(?![0-9])"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text,
                                           range: NSRange(text.startIndex..., in: text))
        else { return nil }
        func group(_ i: Int) -> Int? {
            let range = match.range(at: i)
            guard range.location != NSNotFound,
                  let swiftRange = Range(range, in: text) else { return nil }
            return Int(text[swiftRange])
        }
        guard let major = group(1), let minor = group(2), let revision = group(4)
        else { return nil }
        var components = [major, minor]
        if let patch = group(3) { components.append(patch) }
        return MinisDisplayVersion(components: components, revision: revision)
    }
}

// MARK: - Update info

struct MinisUpdateInfo: Equatable {
    var version: MinisDisplayVersion
    /// Release notes (the GitHub Release body), shown as the changelog.
    var notes: String
    /// Direct download URL of the Release's IPA asset, when present.
    var ipaURL: URL?
    /// The Release web page, as a fallback destination.
    var releasePageURL: URL?
}

// MARK: - Checker

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    enum Origin: Equatable {
        /// Automatic check at launch — popup over the main page.
        case automatic
        /// Manual check from Settings > About — popup on that page.
        case manual
    }

    struct Presentation: Equatable {
        var info: MinisUpdateInfo
        var origin: Origin
    }

    /// Non-nil while the update popup should be on screen.
    @Published private(set) var presentation: Presentation?
    /// True while a manual check is in flight (drives the About row).
    @Published private(set) var isCheckingManually = false

    /// Settings > About toggle. Defaults ON; only an explicit user choice
    /// is stored.
    @Published var autoCheckEnabled: Bool {
        didSet {
            guard autoCheckEnabled != oldValue else { return }
            UserDefaults.standard.set(autoCheckEnabled, forKey: Keys.autoCheck)
        }
    }

    /// Versions the user dismissed with 暂不更新 in this process. They are
    /// not offered again until the next cold launch; a manual check still
    /// shows them.
    private var dismissedThisSession: Set<String> = []
    /// The automatic check runs at most once per cold launch.
    private var didAutoCheckThisLaunch = false

    private enum Keys {
        static let autoCheck = "updateChecker.autoCheckEnabled"
    }

    private init() {
        autoCheckEnabled = UserDefaults.standard.object(forKey: Keys.autoCheck) as? Bool ?? true
    }

    // MARK: Entry points

    /// Called on the first scenePhase -> active of the process. No-op when
    /// the toggle is off or the check already ran this launch.
    func checkOnLaunchIfNeeded() {
        guard autoCheckEnabled, !didAutoCheckThisLaunch else { return }
        didAutoCheckThisLaunch = true
        Task { @MainActor in
            // Let the main page settle first; the popup belongs over it,
            // not over the launch transition.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            do {
                guard let info = try await Self.fetchLatestUpdate(),
                      !dismissedThisSession.contains(info.version.description)
                else { return }   // up to date: stay silent
                withAnimation { presentation = Presentation(info: info, origin: .automatic) }
            } catch {
                MinisToast.showTop(
                    AppLocalized("Update check failed. Please check manually.",
                                 comment: "Automatic update check failure notice"),
                    duration: 2, systemImage: "exclamationmark.triangle.fill")
            }
        }
    }

    /// Settings > About > 检测更新. Always reports an outcome.
    func checkManually() {
        guard !isCheckingManually else { return }
        isCheckingManually = true
        Task { @MainActor in
            defer { isCheckingManually = false }
            do {
                if let info = try await Self.fetchLatestUpdate() {
                    withAnimation { presentation = Presentation(info: info, origin: .manual) }
                } else {
                    MinisToast.showTop(
                        AppLocalized("The app is already up to date.",
                                     comment: "Manual update check: no newer version"),
                        duration: 2, systemImage: "checkmark.circle.fill")
                }
            } catch {
                MinisToast.showTop(
                    AppLocalized("Update check failed: please retry once, or check your network and try again.",
                                 comment: "Manual update check failure notice"),
                    duration: 2, systemImage: "exclamationmark.triangle.fill")
            }
        }
    }

    /// 暂不更新: hide the popup and do not offer this version again in
    /// this session (the next cold launch may).
    func dismissForThisSession() {
        if let version = presentation?.info.version.description {
            dismissedThisSession.insert(version)
        }
        withAnimation { presentation = nil }
    }

    /// 马上更新: TrollStore devices install straight from the Release
    /// asset link; everyone else downloads the IPA in the default
    /// browser.
    func installPresentedUpdate() {
        guard let info = presentation?.info else { return }
        withAnimation { presentation = nil }
        Self.openInstallDestination(for: info)
    }

    // MARK: Fetching

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            var name: String
            var browserDownloadURL: String
            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }
        var tagName: String
        var name: String?
        var body: String?
        var htmlURL: String?
        var assets: [Asset]
        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name, body, assets
            case htmlURL = "html_url"
        }
    }

    /// The latest Release, as an update, when it is newer than the running
    /// build. Returns nil when it is not newer — including legacy
    /// releases whose tag carries no 1.16-N version at all. Throws on
    /// network / HTTP / decoding failure.
    private static func fetchLatestUpdate() async throws -> MinisUpdateInfo? {
        let url = URL(string: "https://api.github.com/repos/make95/OpenMinis/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Minis/\(MinisDisplayVersion.current) (iOS 15.4 port)",
                         forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)

        // Version sources in order of authority: tag, release title, then
        // an asset name (Minis-1.16-2-ios15.4-unsigned.ipa).
        let ipaAssets = release.assets.filter { $0.name.lowercased().hasSuffix(".ipa") }
        let version = MinisDisplayVersion.parse(release.tagName)
            ?? release.name.flatMap(MinisDisplayVersion.parse)
            ?? ipaAssets.lazy.compactMap { MinisDisplayVersion.parse($0.name) }.first
        guard let version, version > MinisDisplayVersion.current else { return nil }

        // Prefer the asset whose name carries this version; fall back to
        // the first IPA asset. Always the Release asset's direct link.
        let asset = ipaAssets.first { $0.name.contains(version.description) } ?? ipaAssets.first
        return MinisUpdateInfo(
            version: version,
            notes: cleanedNotes(release.body ?? ""),
            ipaURL: asset.flatMap { URL(string: $0.browserDownloadURL) },
            releasePageURL: release.htmlURL.flatMap(URL.init(string:)))
    }

    /// Release bodies are Markdown; the popup shows plain text, so drop
    /// heading markers and code fences and keep everything else verbatim.
    private static func cleanedNotes(_ body: String) -> String {
        var lines: [String] = []
        for raw in body.components(separatedBy: .newlines) {
            var line = raw
            if line.hasPrefix("```") { continue }
            while line.hasPrefix("#") { line.removeFirst() }
            lines.append(line.trimmingCharacters(in: .whitespaces).isEmpty && raw.hasPrefix("#")
                         ? "" : line)
        }
        let text = lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty
            ? AppLocalized("No release notes.", comment: "Update popup: empty changelog")
            : text
    }

    // MARK: Installing

    /// Whether TrollStore is installed. Its install URL scheme hijacks
    /// the system Magnifier scheme (apple-magnifier://install?url=...),
    /// which canOpenURL always answers YES for, so presence is probed via
    /// LSApplicationWorkspace instead, plus the trollstore:// scheme some
    /// builds register.
    static var isTrollStoreInstalled: Bool {
        #if os(iOS)
        if let url = URL(string: "trollstore://"),
           UIApplication.shared.canOpenURL(url) {
            return true
        }
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              let workspace = workspaceClass
                  .perform(NSSelectorFromString("defaultWorkspace"))?
                  .takeUnretainedValue() as? NSObject
        else { return false }
        let selector = NSSelectorFromString("applicationProxyForIdentifier:")
        guard workspace.responds(to: selector),
              let proxy = workspace.perform(selector, with: "com.opa334.TrollStore")?
                  .takeUnretainedValue() as? NSObject
        else { return false }
        // A proxy is vended even for apps that are not installed; only an
        // installed app has a bundle URL.
        return proxy.value(forKey: "bundleURL") != nil
        #else
        return false
        #endif
    }

    private static func openInstallDestination(for info: MinisUpdateInfo) {
        #if os(iOS)
        if isTrollStoreInstalled, let ipaURL = info.ipaURL {
            // TrollStore (1.3+, with its URL scheme enabled in its own
            // settings) downloads and installs from the asset's direct
            // link. If nothing handles the scheme, fall back to the
            // browser download below.
            var components = URLComponents()
            components.scheme = "apple-magnifier"
            components.host = "install"
            components.queryItems = [URLQueryItem(name: "url", value: ipaURL.absoluteString)]
            if let installURL = components.url {
                UIApplication.shared.open(installURL, options: [:]) { opened in
                    if !opened { openInBrowser(info) }
                }
                return
            }
        }
        openInBrowser(info)
        #endif
    }

    private static func openInBrowser(_ info: MinisUpdateInfo) {
        #if os(iOS)
        // Default browser downloads the latest IPA asset directly; the
        // Release page is only a fallback when there is no IPA asset.
        guard let url = info.ipaURL ?? info.releasePageURL else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        #endif
    }
}

// MARK: - Popup

/// Hosts the update popup for one origin. Mounted at the app root for the
/// automatic check (over the main page) and inside Settings > About for
/// the manual check (on the current page).
struct UpdatePopupOverlay: View {
    let origin: UpdateChecker.Origin
    @ObservedObject private var checker = UpdateChecker.shared

    var body: some View {
        if let presentation = checker.presentation, presentation.origin == origin {
            UpdateAvailablePopup(info: presentation.info,
                                 onNotNow: { checker.dismissForThisSession() },
                                 onUpdate: { checker.installPresentedUpdate() })
                .transition(.opacity)
                .zIndex(10)
        }
    }
}

/// Translucent card with equal margins on all four sides, never wider or
/// taller than the screen. Header pins the current -> latest version,
/// the changelog scrolls, and the two actions stay at the bottom. Font
/// sizes follow Settings > Appearance > Message Text.
private struct UpdateAvailablePopup: View {
    let info: MinisUpdateInfo
    var onNotNow: () -> Void
    var onUpdate: () -> Void

    @ObservedObject private var fontSettings = FontSettings.shared

    /// Equal inset from every screen edge.
    private let margin: CGFloat = 24

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { onNotNow() }

                card(maxHeight: max(0, geometry.size.height - margin * 2))
                    .frame(width: min(max(0, geometry.size.width - margin * 2), 560))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(margin)
            }
        }
    }

    private func card(maxHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            // Header: current version -> latest version.
            VStack(spacing: 6) {
                Text(AppLocalized("Update Available",
                                  comment: "Update popup title"))
                    .font(.system(size: fontSettings.scaledMessage(20), weight: .semibold))
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    Text(AppLocalized("Current Version",
                                      comment: "Update popup: running version label"))
                        .foregroundStyle(.secondary)
                    Text(MinisDisplayVersion.current.description)
                        .fontWeight(.semibold)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.secondary)
                    Text(AppLocalized("Latest Version",
                                      comment: "Update popup: newest version label"))
                        .foregroundStyle(.secondary)
                    Text(info.version.description)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accentColor)
                }
                .font(.system(size: fontSettings.scaledMessage(15)))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 12)

            Divider()

            // Changelog (the Release notes), scrollable.
            ScrollView {
                Text(info.notes)
                    .font(.system(size: fontSettings.scaledMessage(16.5)))
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
            }
            .frame(maxHeight: .infinity)

            Divider()

            // Actions.
            HStack(spacing: 12) {
                Button(action: onNotNow) {
                    Text(AppLocalized("Not Now — Update Later",
                                      comment: "Update popup: dismiss for this session"))
                        .font(.system(size: fontSettings.scaledMessage(17), weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)

                Button(action: onUpdate) {
                    Text(AppLocalized("Update Now",
                                      comment: "Update popup: install the new version"))
                        .font(.system(size: fontSettings.scaledMessage(17), weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)
        }
        .frame(maxHeight: maxHeight)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.25), radius: 24, y: 8)
    }
}
