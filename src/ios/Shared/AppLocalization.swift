//
//  AppLocalization.swift
//  MinisApp
//
//  [T-ios-inapp-language-string-localized] Makes the in-app language picker
//  actually apply to every localized string, not just some of them.
//
//  The problem
//  -----------
//  `Bundle.enableLanguageOverride()` (MinisApp.swift) swizzles
//  `Bundle.localizedString(forKey:value:table:)` so the in-app language choice
//  is honoured without an app restart. That works for `Text("…")` and UIKit,
//  which route through that ObjC method — but `String(localized:)` does NOT.
//
//  Measured, not assumed. With the swizzle installed:
//
//      NSLocalizedString("k")   -> Bundle.localizedString hits: 1
//      String(localized: "k")   -> Bundle.localizedString hits: 0
//
//  Three interception strategies were tried against a real bundle and all
//  three failed to redirect `String(localized:)`:
//    1. method swizzling `localizedString(forKey:value:table:)`   — bypassed
//    2. `object_setClass` onto a Bundle subclass overriding it    — bypassed
//    3. overriding `preferredLocalizations` / `localizations`     — bypassed
//  `String(localized:)` resolves the table natively inside Foundation and
//  never calls back into the ObjC entry point, so nothing installed on
//  `Bundle.main` can steer it. Setting `AppleLanguages` does work, but only
//  from the NEXT process launch — verified: `preferredLocalizations` does not
//  change within the running process.
//
//  What DOES work is the one documented seam: `String(localized:bundle:)`
//  honours an explicit bundle. Verified against `es.lproj` / `de.lproj` /
//  `en.lproj` — each returns that language's value.
//
//  The fix
//  -------
//  Route every call through `AppBundle.current`, which is the overridden
//  `.lproj` bundle when the user has picked a language in-app, and
//  `Bundle.main` otherwise. This is deliberately generic: it is keyed off
//  whatever language is selected, so de / fr / ja / ko / ru / zh-Hans /
//  zh-Hant / es all behave the same. Nothing here is Spanish-specific.
//

import Foundation

/// The bundle localized lookups should read from.
///
/// Mirrors `Bundle.main.languageBundle` (set by `Bundle.setLanguage(_:)`), so
/// the in-app picker and this helper can never disagree about which language is
/// active. Falls back to `Bundle.main` when no in-app override is set, which is
/// the normal case — the system language then applies exactly as before.
enum AppBundle {
    static var current: Bundle {
        Bundle.main.languageBundle ?? Bundle.main
    }
}

/// Localized string that follows the in-app language override.
///
/// Drop-in replacement for `String(localized:)`. Prefer this over
/// `String(localized:)` anywhere the result is shown to the user: the bare
/// form silently ignores the in-app language setting (see the file comment),
/// which is what produced mixed-language UI for users whose system language
/// differs from their in-app choice.
///
/// `Text("…")` does not need this — SwiftUI's `Text` routes through
/// `NSLocalizedString`, which the existing swizzle already covers.
///
/// - Parameters:
///   - key: the localization key, i.e. the English source string.
///   - comment: translator context, kept so `genstrings`-style extraction and
///     the String Catalog continue to see it.
@_disfavoredOverload
func AppLocalized(_ key: String.LocalizationValue, comment: StaticString? = nil) -> String {
    // Interpolated keys ("\(n) chats") and LocalizationValue variables land
    // here; plain literals take the cached StaticString overload below.
    String(localized: key, bundle: AppBundle.current, comment: comment)
}

/// [T-composer-typing-lag] Plain-literal keys — the vast majority of call
/// sites — resolve here and are memoized per bundle. On iOS 16 each
/// `String(localized:)` re-resolves the bundle and re-reads the strings table
/// (NSBundle initWithPath / preferredLocalizations / localizedStringForKey…),
/// ~25% of the main thread in a Time Profiler trace while a reply streamed,
/// mostly from ToolCapsuleView / AIChatView bodies re-running per token.
///
/// The `LocalizationValue` overload is `@_disfavoredOverload`, so a literal
/// without interpolation picks this one at compile time and the key is known
/// exactly. (A first attempt recovered the key from a `LocalizationValue` by
/// reflection; its layout differs on iOS 16, so the cache never hit there.)
func AppLocalized(_ key: StaticString, comment: StaticString? = nil) -> String {
    let bundle = AppBundle.current
    let plain = key.description
    if let hit = LocalizedStringCache.lookup(plain, bundle: bundle) { return hit }
    let value = String(localized: String.LocalizationValue(plain), bundle: bundle, comment: comment)
    LocalizedStringCache.store(value, for: plain, bundle: bundle)
    return value
}

/// [T-composer-typing-lag] Process-wide memo for `AppLocalized`, keyed by the
/// localization key and scoped to the bundle it was resolved from, so an
/// in-app language switch (a different `.lproj` bundle) starts a fresh table.
enum LocalizedStringCache {
    private static let lock = NSLock()
    private static var table: [String: String] = [:]
    private static var tableBundle: ObjectIdentifier?
    /// Bounds memory if a caller ever feeds unbounded distinct keys.
    static let capacity = 4096

    static func lookup(_ key: String, bundle: Bundle) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard tableBundle == ObjectIdentifier(bundle) else { return nil }
        return table[key]
    }

    static func store(_ value: String, for key: String, bundle: Bundle) {
        lock.lock(); defer { lock.unlock() }
        let id = ObjectIdentifier(bundle)
        if tableBundle != id || table.count >= capacity {
            table.removeAll(keepingCapacity: true)
            tableBundle = id
        }
        table[key] = value
    }
}

/// `LocalizedStringResource` overload, for call sites that already hold a
/// resource (App Intents build these) rather than a literal key.
///
/// [T-composer-typing-lag] Labeled on purpose. Unlabeled, a string literal can
/// convert to `LocalizedStringResource` too, and overload resolution picked
/// THIS overload for every `AppLocalized("…")` written without `comment:` —
/// most call sites. That bypassed the StaticString cache (the iOS 16 trace
/// still showed AppLocalized at 18% of the main thread while merely typing)
/// and the in-app language bundle alike. With the label, literals can only
/// reach the StaticString (plain) or LocalizationValue (interpolated) forms.
@available(iOS 16.0, *)
func AppLocalized(resource: LocalizedStringResource) -> String {
    // A LocalizedStringResource carries its own bundle reference, so it cannot
    // be re-pointed the way a literal key can. Resolve it as-is rather than
    // pretending the override applies.
    String(localized: resource)
}

/// [batch24] Display-layer localisation for the small system text inside
/// a conversation: error banners, compaction dividers / status rows,
/// fallback reason lines and tool-capsule titles.
///
/// These strings are stored (and classified / matched) in canonical
/// English — `LLMError.errorDescription`, the compaction status rows,
/// "N messages compacted", the group-fallback trail — so localising at
/// creation would freeze whatever language was active then and break
/// the substring classifiers. Instead the stored text stays canonical
/// and every render site passes it through here, which also fixes
/// history written before this existed (the 1.16-3 report: "Provider
/// error [400] You didn't provide an API key…", "Already compacted up
/// to this point.", "View app screenshot" in a Chinese app).
///
/// Provider raw errors are never hidden: a recognised failure gets a
/// localised main line with the vendor's own words kept after it, and
/// an unrecognised one keeps the vendor text verbatim behind a
/// localised prefix. Long-press Copy Error still copies the raw stored
/// string.
enum ChatSystemText {

    /// A stored system / error string as it should read in the app
    /// language. Unknown text passes through unchanged (user content,
    /// file paths, download notices with URLs, …).
    static func localized(_ raw: String) -> String {
        raw.components(separatedBy: "\n")
            .map(localizedLine)
            .joined(separator: "\n")
    }

    private static func localizedLine(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return line }
        // Fallback trail line: "⚠️ <model> (<provider>): <reason>".
        if trimmed.hasPrefix("⚠️") {
            let rest = String(trimmed.dropFirst("⚠️".count))
                .trimmingCharacters(in: .whitespaces)
            if let sep = rest.range(of: "): ") {
                let head = String(rest[..<sep.upperBound])
                let reason = String(rest[sep.upperBound...])
                return "⚠️ \(head)\(localizedLine(reason))"
            }
            return "⚠️ \(localizedLine(rest))"
        }
        switch trimmed {
        case "Compacting conversation...", "Compacting conversation…":
            return AppLocalized("Compacting conversation…",
                                comment: "Chat system row: compaction in progress")
        case "Already compacted up to this point.":
            return AppLocalized("Already compacted up to this point.",
                                comment: "Chat system row: nothing new to compact")
        case "Nothing to compact.":
            return AppLocalized("Nothing to compact.",
                                comment: "Chat system row: compaction range empty")
        case "Compaction cancelled.":
            return AppLocalized("Compaction cancelled.",
                                comment: "Chat system row: compaction cancelled")
        case "Compaction failed: could not anchor marker to a persisted message.":
            return AppLocalized("Compaction failed: could not anchor it to a saved message.",
                                comment: "Chat system row: compaction marker anchor failed")
        case "Rate limited":
            return AppLocalized("Rate limited",
                                comment: "Chat error: provider rate limit")
        case "Invalid API key":
            return AppLocalized("Invalid API key",
                                comment: "Chat error: provider rejected the API key")
        case "Request was cancelled":
            return AppLocalized("Request was cancelled",
                                comment: "Chat error: request cancelled")
        case "Retries exhausted":
            return AppLocalized("Retries exhausted",
                                comment: "Chat error: auto-retry ladder exhausted")
        case "Empty response":
            return AppLocalized("Empty response",
                                comment: "Chat error: provider returned nothing")
        case "Error":
            return AppLocalized("Error", comment: "Chat error: generic fallback reason")
        case "Cannot compact while processing.":
            return AppLocalized("Cannot compact while a task is running. Try again when it finishes.",
                                comment: "Chat system row: compaction blocked by a running task")
        case "Not enough messages to compact.":
            return AppLocalized("Not enough messages to compact yet.",
                                comment: "Chat system row: compaction range too small")
        case "Cannot compact: boundary not in memory history.":
            return AppLocalized("Compaction failed: could not find the messages to compact. Reopen the chat and retry.",
                                comment: "Chat system row: compaction boundary missing")
        case "Cannot compact: no active session.":
            return AppLocalized("Compaction failed: no active session. Reopen the chat and retry.",
                                comment: "Chat system row: compaction without a session")
        default:
            break
        }
        // "Compacting with <model>..." status.
        if trimmed.hasPrefix("Compacting with "), trimmed.hasSuffix("...") {
            let model = String(trimmed.dropFirst("Compacting with ".count).dropLast(3))
            return String(format: AppLocalized("Compacting with %@…",
                                               comment: "Chat system row: compaction model"),
                          model)
        }
        // "N messages compacted" divider.
        if trimmed.hasSuffix(" messages compacted"),
           let count = Int(trimmed.dropLast(" messages compacted".count)) {
            return String(format: AppLocalized("%lld messages compacted",
                                               comment: "Chat divider: messages folded into the summary"),
                          count)
        }
        // "Retry segments A+B..." compaction status.
        if trimmed.hasPrefix("Retry segments "), trimmed.hasSuffix("...") {
            let pair = trimmed.dropFirst("Retry segments ".count).dropLast(3)
            let halves = pair.split(separator: "+")
            if halves.count == 2, let a = Int(halves[0]), let b = Int(halves[1]) {
                return String(format: AppLocalized("Retrying in segments %lld+%lld…",
                                                   comment: "Chat system row: compaction split retry"),
                              a, b)
            }
        }
        for (prefix, key) in [
            ("Compaction failed after retrying in segments: ",
             "Compaction failed after retrying in segments"),
            ("Compaction failed: ", "Compaction failed"),
            ("Network error: ", "Network error"),
            ("Service temporarily unavailable: ", "Service temporarily unavailable"),
            ("Decoding error: ", "Could not read the provider response"),
            ("Unknown error: ", "Unknown error"),
            ("Invalid API key: ", "Invalid API key"),
        ] where trimmed.hasPrefix(prefix) {
            let detail = String(trimmed.dropFirst(prefix.count))
            return "\(AppLocalized(String.LocalizationValue(key))): \(localizedLine(detail))"
        }
        if let provider = providerError(trimmed) { return provider }
        return line
    }

    /// "Provider error: [400] <vendor words>" (colon optional — some
    /// relays' text arrives without it) as a localised main line. A
    /// recognised cause is stated in the app language with the vendor's
    /// original kept after it; anything else keeps the vendor text
    /// verbatim behind the localised prefix.
    private static func providerError(_ line: String) -> String? {
        var rest: Substring?
        if line.hasPrefix("Provider error: ") {
            rest = line.dropFirst("Provider error: ".count)
        } else if line.hasPrefix("Provider error ") {
            rest = line.dropFirst("Provider error ".count)
        }
        guard var body = rest else { return nil }
        var code: String?
        if body.hasPrefix("["), let close = body.firstIndex(of: "]") {
            code = String(body[body.index(after: body.startIndex)..<close])
            body = body[body.index(after: close)...]
                .drop(while: { $0 == " " || $0 == ":" })
        }
        let message = String(body).trimmingCharacters(in: .whitespaces)
        let head = AppLocalized("Provider error", comment: "Chat error banner prefix")
            + (code.map { " [\($0)]" } ?? "")
        guard !message.isEmpty else { return head }
        if let cause = recognisedCause(message) {
            return "\(head): \(cause) (\(AppLocalized("Original error", comment: "Chat error: vendor's own words follow")): \(message))"
        }
        return "\(head): \(message)"
    }

    /// The common provider failures, stated in the app language. Nil
    /// for anything unrecognised — the vendor text then stands alone.
    private static func recognisedCause(_ message: String) -> String? {
        let m = message.lowercased()
        func has(_ needles: [String]) -> Bool { needles.contains { m.contains($0) } }
        if has(["didn't provide an api key", "did not provide an api key",
                "no api key provided", "missing api key",
                "api key is required", "authorization header"]) {
            return AppLocalized("No API key was provided. Add one in Settings and retry.",
                                comment: "Chat error cause: missing API key")
        }
        if has(["invalid api key", "incorrect api key", "invalid_api_key",
                "authentication failed", "unauthorized", "invalid token"]) {
            return AppLocalized("The API key was rejected. Check it in Settings and retry.",
                                comment: "Chat error cause: rejected API key")
        }
        if has(["rate limit", "too many requests", "rate_limit"]) {
            return AppLocalized("Too many requests right now. Wait a moment and retry.",
                                comment: "Chat error cause: rate limited")
        }
        if has(["context length", "context window", "prompt is too long",
                "input exceeds", "too many tokens", "maximum context"]) {
            return AppLocalized("The conversation is too long for this model. Compact it or start a new session.",
                                comment: "Chat error cause: context overflow")
        }
        if has(["insufficient balance", "insufficient quota", "insufficient_quota",
                "out of credits", "billing", "payment required"]) {
            return AppLocalized("The provider account has insufficient balance or quota.",
                                comment: "Chat error cause: balance or quota")
        }
        if has(["model not found", "model_not_found", "does not exist",
                "unknown model", "invalid model"]) {
            return AppLocalized("The model was not found. Check the model id in Settings.",
                                comment: "Chat error cause: unknown model")
        }
        if has(["overloaded", "service unavailable", "temporarily unavailable",
                "server is busy", "try again later"]) {
            return AppLocalized("The provider is busy or unavailable. Retry in a moment.",
                                comment: "Chat error cause: provider overloaded")
        }
        if has(["timed out", "timeout", "deadline exceeded"]) {
            return AppLocalized("The request timed out. Retry in a moment.",
                                comment: "Chat error cause: timeout")
        }
        return nil
    }

    /// A model-written tool title ("View app screenshot") in the app
    /// language when it is one of the stock phrases models emit in
    /// English regardless of the conversation language. Anything else
    /// is the model's own summary and passes through — the tool
    /// definitions also instruct titles in the user's language.
    static func localizedToolTitle(_ raw: String) -> String {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "view app screenshot", "view screenshot", "inspect screenshot",
             "view the screenshot", "check screenshot":
            return AppLocalized("View app screenshot",
                                comment: "Tool capsule title: look at a screenshot")
        case "take screenshot", "take a screenshot",
             "take screenshot of current page", "capture screenshot":
            return AppLocalized("Take a screenshot",
                                comment: "Tool capsule title: capture a screenshot")
        case "open webpage", "open web page", "open browser":
            return AppLocalized("Open webpage",
                                comment: "Tool capsule title: open a web page")
        case "read file", "view file":
            return AppLocalized("Read file", comment: "Tool capsule title: read a file")
        case "write file", "create file":
            return AppLocalized("Write file", comment: "Tool capsule title: write a file")
        case "edit file":
            return AppLocalized("Edit file", comment: "Tool capsule title: edit a file")
        case "run command", "execute command", "run shell command":
            return AppLocalized("Run command", comment: "Tool capsule title: run a shell command")
        case "search files", "find files":
            return AppLocalized("Search files", comment: "Tool capsule title: search files")
        case "search the web", "web search":
            return AppLocalized("Search the web", comment: "Tool capsule title: web search")
        default:
            return raw
        }
    }
}
