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
//  [batch23-A] Multi-source fetching. The anonymous GitHub REST API is
//  rate-limited to 60 requests/hour/IP, and users behind a shared proxy
//  IP routinely hit 403s, so the primary source is now the unrated web
//  surface: the /releases/latest redirect yields the tag, the
//  releases.atom feed yields the notes, and the IPA asset URL is
//  constructed from the workflow's fixed naming rule
//  (Minis-<version>-ios15.4-unsigned.ipa). The REST API remains as a
//  fallback when the web source fails, and vice versa any failure
//  (403 included) falls through to the next source. All parsing is in
//  MinisUpdateSourceParsing below: pure Foundation, no UI, so the
//  standalone tests can compile and exercise it offline.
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

// MARK: - Source parsing (pure, offline-testable)

/// Parsers for the unrated web sources (redirect, Atom feed, raw
/// changelog) plus the constructed asset URL. No networking and no UI
/// here; UpdateChecker feeds these the fetched strings.
enum MinisUpdateSourceParsing {
    static let repoWebBase = "https://github.com/make95/OpenMinis"

    /// Tag from a /releases/latest redirect target
    /// (https://github.com/make95/OpenMinis/releases/tag/<tag>), or nil
    /// when the URL is not a release-tag URL. Accepts a relative
    /// Location value too.
    static func tag(fromRedirectLocation location: String) -> String? {
        let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = trimmed.range(of: "/releases/tag/") else { return nil }
        var tag = String(trimmed[range.upperBound...])
        // Drop any query/fragment/trailing path segments.
        for separator in ["?", "#", "/"] {
            if let cut = tag.range(of: separator) {
                tag = String(tag[..<cut.lowerBound])
            }
        }
        let decoded = tag.removingPercentEncoding ?? tag
        return decoded.isEmpty ? nil : decoded
    }

    /// Release web page for a tag.
    static func releasePageURL(tag: String) -> URL? {
        let encoded = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        return URL(string: "\(repoWebBase)/releases/tag/\(encoded)")
    }

    /// Direct IPA download URL, constructed from the CI workflow's
    /// fixed asset naming rule
    /// (.github/workflows/build-ios15-ipa.yml:
    /// IPA="Minis-${MINIS_VERSION}-ios15.4-unsigned.ipa", uploaded to
    /// the Release tagged ios15.4-v<version>-b<run>). Verified against
    /// the 1.16-2 Release asset Minis-1.16-2-ios15.4-unsigned.ipa; the
    /// same rule names the 1.16-3 asset Minis-1.16-3-ios15.4-unsigned.ipa.
    static func ipaDownloadURL(tag: String, version: MinisDisplayVersion) -> URL? {
        let encodedTag = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        return URL(string: "\(repoWebBase)/releases/download/\(encodedTag)/Minis-\(version)-ios15.4-unsigned.ipa")
    }

    /// Notes for `tag` from the releases.atom feed: the matching
    /// entry's <content> (escaped HTML) rendered as plain text. Falls
    /// back to the first entry when no entry links to the tag (the
    /// feed is newest-first, so the first entry is the latest
    /// release). Returns nil when the feed has no usable entry.
    static func notes(fromAtomFeed xml: String, tag: String) -> String? {
        let entries = xml.components(separatedBy: "<entry>")
            .dropFirst()
            .map { $0.components(separatedBy: "</entry>").first ?? $0 }
        guard !entries.isEmpty else { return nil }
        let encodedTag = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        let entry = entries.first {
            $0.contains("/releases/tag/\(tag)") || $0.contains("/releases/tag/\(encodedTag)")
        } ?? entries[0]
        guard let content = xmlElementText(entry, name: "content") else { return nil }
        let text = plainText(fromHTML: unescapeXMLEntities(content))
        return text.isEmpty ? nil : text
    }

    /// The IOS15_CHANGELOG.md section for a version (raw file on the
    /// ios15-port branch), used only when the Atom feed is unusable.
    /// Sections are headed by a line containing the version; the
    /// section runs until the next heading of the same or higher level.
    static func notes(fromChangelog markdown: String,
                      version: MinisDisplayVersion) -> String? {
        let lines = markdown.components(separatedBy: .newlines)
        var start: Int?
        var startLevel = 0
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("#"), trimmed.contains(version.description)
            else { continue }
            start = index
            startLevel = trimmed.prefix(while: { $0 == "#" }).count
            break
        }
        guard let start else { return nil }
        var section: [String] = []
        for line in lines.dropFirst(start + 1) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#"),
               trimmed.prefix(while: { $0 == "#" }).count <= startLevel {
                break
            }
            section.append(line)
        }
        let text = cleanedNotes(section.joined(separator: "\n"))
        return text.isEmpty ? nil : text
    }

    /// Inner text of the first <name ...>...</name> element, verbatim
    /// (entities still escaped; the caller unescapes).
    static func xmlElementText(_ xml: String, name: String) -> String? {
        guard let open = xml.range(of: "<\(name)"),
              let openEnd = xml.range(of: ">", range: open.upperBound..<xml.endIndex),
              let close = xml.range(of: "</\(name)>",
                                    range: openEnd.upperBound..<xml.endIndex)
        else { return nil }
        return String(xml[openEnd.upperBound..<close.lowerBound])
    }

    /// &lt; &gt; &amp; &quot; &apos; and numeric entities, one pass
    /// left to right so "&amp;lt;" stays the literal text "&lt;".
    static func unescapeXMLEntities(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let tail = rest[amp...]
            guard let semi = tail.firstIndex(of: ";"),
                  tail.distance(from: tail.startIndex, to: semi) <= 10
            else {
                result += "&"
                rest = rest[rest.index(after: amp)...]
                continue
            }
            let entity = String(tail[tail.index(after: tail.startIndex)..<semi])
            switch entity {
            case "lt": result += "<"
            case "gt": result += ">"
            case "amp": result += "&"
            case "quot": result += "\""
            case "apos": result += "'"
            default:
                if entity.hasPrefix("#x") || entity.hasPrefix("#X"),
                   let value = UInt32(entity.dropFirst(2), radix: 16),
                   let scalar = Unicode.Scalar(value) {
                    result += String(scalar)
                } else if entity.hasPrefix("#"),
                          let value = UInt32(entity.dropFirst()),
                          let scalar = Unicode.Scalar(value) {
                    result += String(scalar)
                } else {
                    result += "&" + entity + ";"
                }
            }
            rest = tail[tail.index(after: semi)...]
        }
        result += rest
        return result
    }

    /// Release-note HTML (from the Atom feed) as plain text: block
    /// elements become line breaks, list items get a "- " prefix, all
    /// other tags drop, entities unescape, blank runs collapse.
    static func plainText(fromHTML html: String) -> String {
        var text = html
        let replacements: [(String, String)] = [
            ("(?i)<br\\s*/?>", "\n"),
            ("(?i)</(p|div|h[1-6]|ul|ol|blockquote|pre|tr)>", "\n"),
            ("(?i)<li[^>]*>", "\n- "),
            ("(?i)</li>", ""),
            ("<[^>]+>", ""),
        ]
        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement,
                                             options: .regularExpression)
        }
        text = unescapeXMLEntities(text)
        var lines: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty ?? false { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// Release bodies are Markdown; the popup shows plain text, so drop
    /// heading markers and code fences and keep everything else
    /// verbatim. Empty result means "no notes" (the caller substitutes
    /// the localized placeholder).
    static func cleanedNotes(_ body: String) -> String {
        var lines: [String] = []
        for raw in body.components(separatedBy: .newlines) {
            var line = raw
            if line.hasPrefix("```") { continue }
            while line.hasPrefix("#") { line.removeFirst() }
            lines.append(line.trimmingCharacters(in: .whitespaces).isEmpty && raw.hasPrefix("#")
                         ? "" : line)
        }
        return lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Automatic failure reminder budget

/// [batch23-A] The automatic (launch) check's failure toast shows at
/// most twice per calendar day; further failures that day stay silent
/// and the budget resets the next day. Manual checks never consult
/// this. Pure decision logic; UpdateChecker persists day + count.
enum AutoCheckFailureBudget {
    static let maxRemindersPerDay = 2

    /// Whether a failure on `today` may remind, given the persisted
    /// day/count, and the day/count to persist afterwards. A stored
    /// day other than today (including none) resets the count.
    static func decide(storedDay: String?, storedCount: Int, today: String)
        -> (remind: Bool, day: String, count: Int)
    {
        let countSoFar = storedDay == today ? max(0, storedCount) : 0
        guard countSoFar < maxRemindersPerDay else {
            return (remind: false, day: today, count: countSoFar)
        }
        return (remind: true, day: today, count: countSoFar + 1)
    }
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
        /// [batch23-A] Day (yyyy-MM-dd, local) and count of automatic
        /// failure reminders already shown, capped per day by
        /// AutoCheckFailureBudget.
        static let autoFailureDay = "updateChecker.autoFailureReminderDay"
        static let autoFailureCount = "updateChecker.autoFailureReminderCount"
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
                // [batch23-A] At most two automatic failure reminders
                // per day; past that, fail silently until tomorrow.
                // Manual checks are never budgeted.
                guard Self.consumeAutoFailureReminderBudget() else { return }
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

    /// [batch23-A] Records one automatic failure reminder against
    /// today's budget; returns whether the toast may show.
    private static func consumeAutoFailureReminderBudget(now: Date = Date()) -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: now)
        let defaults = UserDefaults.standard
        let decision = AutoCheckFailureBudget.decide(
            storedDay: defaults.string(forKey: Keys.autoFailureDay),
            storedCount: defaults.integer(forKey: Keys.autoFailureCount),
            today: today)
        defaults.set(decision.day, forKey: Keys.autoFailureDay)
        defaults.set(decision.count, forKey: Keys.autoFailureCount)
        return decision.remind
    }

    /// The latest Release, as an update, when it is newer than the
    /// running build. Returns nil when it is not newer — including
    /// legacy releases whose tag carries no 1.16-N version at all.
    /// Throws only when every source failed.
    ///
    /// [batch23-A] Source order: (1) the unrated web surface —
    /// /releases/latest redirect for the tag, releases.atom (then the
    /// raw IOS15_CHANGELOG.md) for the notes, constructed asset URL;
    /// (2) the REST API, whose anonymous 60/hour/IP quota shared proxy
    /// IPs exhaust (403). A failure in one source falls through to
    /// the next; a source that answers "not newer" is authoritative
    /// and does not fall through.
    private static func fetchLatestUpdate() async throws -> MinisUpdateInfo? {
        do {
            return try await fetchLatestUpdateViaWeb()
        } catch {
            return try await fetchLatestUpdateViaAPI()
        }
    }

    /// Stops URLSession from following a redirect so the caller can
    /// read the Location header itself.
    private final class RedirectStopper: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func makeRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Minis/\(MinisDisplayVersion.current) (iOS 15.4 port)",
                         forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Primary source: github.com redirect + Atom feed. Neither is
    /// subject to the REST API's anonymous rate limit.
    private static func fetchLatestUpdateViaWeb() async throws -> MinisUpdateInfo? {
        let latestURL = URL(string: "\(MinisUpdateSourceParsing.repoWebBase)/releases/latest")!
        let (_, response) = try await URLSession.shared.data(
            for: makeRequest(latestURL), delegate: RedirectStopper())
        guard let http = response as? HTTPURLResponse,
              (300..<400).contains(http.statusCode),
              let location = http.value(forHTTPHeaderField: "Location"),
              let tag = MinisUpdateSourceParsing.tag(fromRedirectLocation: location),
              let version = MinisDisplayVersion.parse(tag)
        else { throw URLError(.badServerResponse) }
        guard version > MinisDisplayVersion.current else { return nil }

        let notes = await fetchNotes(tag: tag, version: version)
        return MinisUpdateInfo(
            version: version,
            notes: notes.isEmpty
                ? AppLocalized("No release notes.", comment: "Update popup: empty changelog")
                : notes,
            ipaURL: MinisUpdateSourceParsing.ipaDownloadURL(tag: tag, version: version),
            releasePageURL: MinisUpdateSourceParsing.releasePageURL(tag: tag))
    }

    /// Update notes for the web source: releases.atom first, then the
    /// raw IOS15_CHANGELOG.md section. Best-effort — an empty result
    /// still lets the update prompt show with the placeholder text,
    /// rather than failing the whole check over the changelog.
    private static func fetchNotes(tag: String,
                                   version: MinisDisplayVersion) async -> String {
        let atomURL = URL(string: "\(MinisUpdateSourceParsing.repoWebBase)/releases.atom")!
        if let (data, response) = try? await URLSession.shared.data(for: makeRequest(atomURL)),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let xml = String(data: data, encoding: .utf8),
           let notes = MinisUpdateSourceParsing.notes(fromAtomFeed: xml, tag: tag) {
            return notes
        }
        let changelogURL = URL(string:
            "https://raw.githubusercontent.com/make95/OpenMinis/ios15-port/IOS15_CHANGELOG.md")!
        if let (data, response) = try? await URLSession.shared.data(for: makeRequest(changelogURL)),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let markdown = String(data: data, encoding: .utf8),
           let notes = MinisUpdateSourceParsing.notes(fromChangelog: markdown,
                                                      version: version) {
            return notes
        }
        return ""
    }

    /// Fallback source: the REST API (rate-limited anonymously, but
    /// authoritative for asset names when it answers).
    private static func fetchLatestUpdateViaAPI() async throws -> MinisUpdateInfo? {
        let url = URL(string: "https://api.github.com/repos/make95/OpenMinis/releases/latest")!
        var request = makeRequest(url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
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
        let notes = MinisUpdateSourceParsing.cleanedNotes(release.body ?? "")
        return MinisUpdateInfo(
            version: version,
            notes: notes.isEmpty
                ? AppLocalized("No release notes.", comment: "Update popup: empty changelog")
                : notes,
            ipaURL: asset.flatMap { URL(string: $0.browserDownloadURL) },
            releasePageURL: release.htmlURL.flatMap(URL.init(string:)))
    }

    // MARK: Installing

    /// Bundle identifiers of TrollStore and TrollStore Lite, verified
    /// against opa334/TrollStore source (TrollStore/Resources/Info.plist
    /// CFBundleIdentifier com.opa334.TrollStore;
    /// TrollStoreLite/Resources/Info.plist com.opa334.TrollStoreLite —
    /// the lowercase com.opa334.trollstore[ lite] forms are the Debian
    /// package names, probed too in case a build registers those).
    private static let trollStoreBundleIDs = [
        "com.opa334.TrollStore",
        "com.opa334.TrollStoreLite",
        "com.opa334.trollstore",
        "com.opa334.trollstorelite",
    ]

    /// Whether TrollStore (or Lite) is installed.
    ///
    /// [batch23-A] Why the old probe missed installed TrollStores:
    /// (1) TrollStore deliberately registers NO trollstore:// scheme
    /// (anti-jailbreak-detection; its only scheme is the hijacked
    /// system apple-magnifier://, per opa334/TrollStore README +
    /// Info.plist), so canOpenURL("trollstore://") is always false;
    /// canOpenURL("apple-magnifier://") is always true (system
    /// Magnifier) and proves nothing. (2) The single bundle id probed
    /// missed TrollStore Lite, the variant jailbroken devices run.
    /// Detection is therefore layered, any hit wins:
    ///   a. LSApplicationWorkspace.allInstalledApplications scanned
    ///      for a bundle id / display name containing "trollstore"
    ///      (authoritative: only installed apps are listed);
    ///   b. applicationProxyForIdentifier: for each known bundle id,
    ///      requiring a bundleURL (a proxy is vended even for apps
    ///      that are not installed, but then bundleURL is nil);
    ///   c. canOpenURL("trollstore://") for forks that register it.
    static var isTrollStoreInstalled: Bool {
        #if os(iOS)
        if let workspace = lsApplicationWorkspace() {
            if installedAppsContainTrollStore(workspace) { return true }
            if trollStoreBundleIDs.contains(where: {
                applicationProxyIsInstalled(workspace, bundleID: $0)
            }) { return true }
        }
        if let url = URL(string: "trollstore://"),
           UIApplication.shared.canOpenURL(url) {
            return true
        }
        return false
        #else
        return false
        #endif
    }

    #if os(iOS)
    private static func lsApplicationWorkspace() -> NSObject? {
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type
        else { return nil }
        return workspaceClass
            .perform(NSSelectorFromString("defaultWorkspace"))?
            .takeUnretainedValue() as? NSObject
    }

    /// KVC read guarded by responds(to:): value(forKey:) raises an
    /// uncatchable NSUnknownKeyException for a missing key.
    private static func proxyValue(_ proxy: NSObject, _ key: String) -> Any? {
        guard proxy.responds(to: NSSelectorFromString(key)) else { return nil }
        return proxy.value(forKey: key)
    }

    private static func installedAppsContainTrollStore(_ workspace: NSObject) -> Bool {
        let selector = NSSelectorFromString("allInstalledApplications")
        guard workspace.responds(to: selector),
              let apps = workspace.perform(selector)?
                  .takeUnretainedValue() as? [NSObject]
        else { return false }
        return apps.contains { proxy in
            let bundleID = (proxyValue(proxy, "bundleIdentifier") as? String) ?? ""
            let name = (proxyValue(proxy, "localizedName") as? String) ?? ""
            return bundleID.lowercased().contains("trollstore")
                || name.lowercased().contains("trollstore")
        }
    }

    private static func applicationProxyIsInstalled(_ workspace: NSObject,
                                                    bundleID: String) -> Bool {
        let selector = NSSelectorFromString("applicationProxyForIdentifier:")
        guard workspace.responds(to: selector),
              let proxy = workspace.perform(selector, with: bundleID)?
                  .takeUnretainedValue() as? NSObject
        else { return false }
        return proxyValue(proxy, "bundleURL") != nil
    }
    #endif

    private static func openInstallDestination(for info: MinisUpdateInfo) {
        #if os(iOS)
        if isTrollStoreInstalled, let ipaURL = info.ipaURL {
            // [batch23-A] Detected TrollStore/Lite always installs via
            // apple-magnifier://install?url=<ipa> (verified against
            // opa334/TrollStore TSSceneDelegate: host "install", query
            // item "url", value percent-decoded by NSURLComponents —
            // URLComponents below encodes it). The scheme ships
            // enabled in TrollStore's Info.plist; if the user disabled
            // it in TrollStore settings the system Magnifier opens
            // instead, which open() reports as success, so that case
            // cannot fall back automatically. If nothing handles the
            // scheme at all, fall back to the browser download below.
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
