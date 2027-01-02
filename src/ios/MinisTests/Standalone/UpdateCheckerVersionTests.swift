#!/usr/bin/env swift
// [batch21-D] Version scheme 1.16-1, 1.16-2, ... and the in-app update
// check against make95/OpenMinis GitHub Releases.
//
//   [1] MinisDisplayVersion (shipping code, extracted and compiled
//       standalone): parsing Release tags / titles / asset names, the
//       legacy ios15.4-b121 tag yielding NO version (never a false
//       update), and 1.16-N ordering.
//   [1b] [batch23-A] MinisUpdateSourceParsing + AutoCheckFailureBudget
//       (same slice): redirect-tag parsing, constructed IPA URL,
//       releases.atom notes, changelog-section notes, and the
//       twice-a-day automatic failure reminder budget.
//   [2] source guards: Version.xcconfig is the single source, the
//       workflow names the IPA/tag/title from it, About has the toggle
//       + manual check, and the exact toast wording is localized.
//
// Run: swift UpdateCheckerVersionTests.swift   (needs swiftc)
import Foundation

var failures = 0
func check(_ label: String, _ cond: Bool) {
    print(cond ? "  ✅ \(label)" : "  ❌ \(label)")
    if !cond { failures += 1 }
}
func source(_ rel: String) -> String {
    let ios = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return (try? String(contentsOf: ios.appendingPathComponent(rel), encoding: .utf8)) ?? ""
}
func repoSource(_ rel: String) -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    return (try? String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)) ?? ""
}

// MARK: - [1] shipping MinisDisplayVersion, compiled standalone

let checker = source("Shared/Platform/UpdateChecker.swift")
check("UpdateChecker.swift found", !checker.isEmpty)
if let start = checker.range(of: "struct MinisDisplayVersion"),
   let end = checker.range(of: "// MARK: - Checker") {
    let versionCode = String(checker[start.lowerBound..<end.lowerBound])
    let harness = """
    import Foundation
    \(versionCode)
    func expect(_ label: String, _ got: String?, _ want: String?) {
        if got == want { print("  ✅ \\(label)") }
        else { print("  ❌ \\(label) — expected \\(want ?? "nil"), got \\(got ?? "nil")"); exit(1) }
    }
    expect("tag ios15.4-v1.16-1-b122", MinisDisplayVersion.parse("ios15.4-v1.16-1-b122")?.description, "1.16-1")
    // [batch22-D] The 1.16-2 release as a running 1.16-1 sees it: tag,
    // and CFBundleShortVersionString itself now carrying "1.16-2".
    expect("tag ios15.4-v1.16-2-b130", MinisDisplayVersion.parse("ios15.4-v1.16-2-b130")?.description, "1.16-2")
    expect("CFBundleShortVersionString 1.16-2", MinisDisplayVersion.parse("1.16-2")?.description, "1.16-2")
    expect("legacy tag ios15.4-b121 is no version", MinisDisplayVersion.parse("ios15.4-b121")?.description, nil)
    expect("asset name", MinisDisplayVersion.parse("Minis-1.16-2-ios15.4-unsigned.ipa")?.description, "1.16-2")
    expect("release title", MinisDisplayVersion.parse("OpenMinis iOS 15.4 移植版 1.16-2（build 130）")?.description, "1.16-2")
    expect("date is no version", MinisDisplayVersion.parse("2027-01-02")?.description, nil)
    expect("bare marketing is no version", MinisDisplayVersion.parse("1.16")?.description, nil)
    let v1 = MinisDisplayVersion.parse("1.16-1")!, v2 = MinisDisplayVersion.parse("1.16-2")!
    let vNext = MinisDisplayVersion.parse("1.17-1")!, v9 = MinisDisplayVersion.parse("1.16-9")!
    expect("1.16-2 > 1.16-1", String(v2 > v1), "true")
    expect("1.16-1 not > itself", String(v1 > v1), "false")
    expect("1.17-1 > 1.16-9", String(vNext > v9), "true")

    // [batch23-A] redirect -> tag -> constructed IPA URL
    expect("redirect tag", MinisUpdateSourceParsing.tag(fromRedirectLocation: "https://github.com/make95/OpenMinis/releases/tag/ios15.4-v1.16-3-b140"), "ios15.4-v1.16-3-b140")
    expect("relative redirect tag", MinisUpdateSourceParsing.tag(fromRedirectLocation: "/make95/OpenMinis/releases/tag/ios15.4-v1.16-3-b140"), "ios15.4-v1.16-3-b140")
    expect("non-tag redirect is nil", MinisUpdateSourceParsing.tag(fromRedirectLocation: "https://github.com/make95/OpenMinis/releases"), nil)
    let v3 = MinisDisplayVersion.parse("1.16-3")!
    expect("constructed IPA URL 1.16-3",
           MinisUpdateSourceParsing.ipaDownloadURL(tag: "ios15.4-v1.16-3-b140", version: v3)?.absoluteString,
           "https://github.com/make95/OpenMinis/releases/download/ios15.4-v1.16-3-b140/Minis-1.16-3-ios15.4-unsigned.ipa")
    expect("release page URL",
           MinisUpdateSourceParsing.releasePageURL(tag: "ios15.4-v1.16-3-b140")?.absoluteString,
           "https://github.com/make95/OpenMinis/releases/tag/ios15.4-v1.16-3-b140")
    // [batch23-A] releases.atom notes: matching entry wins, HTML -> text
    let atom = """
    <?xml version="1.0" encoding="UTF-8"?>
    <feed><entry><title>1.16-3</title><link href="https://github.com/make95/OpenMinis/releases/tag/ios15.4-v1.16-3-b140"/><content type="html">&lt;h3&gt;1.16-3&lt;/h3&gt;&lt;ul&gt;&lt;li&gt;修复 &amp;amp; 优化&lt;/li&gt;&lt;li&gt;第二项&lt;/li&gt;&lt;/ul&gt;</content></entry><entry><title>1.16-2</title><link href="https://github.com/make95/OpenMinis/releases/tag/ios15.4-v1.16-2-b133"/><content type="html">&lt;p&gt;旧版说明&lt;/p&gt;</content></entry></feed>
    """
    expect("atom notes for tag",
           MinisUpdateSourceParsing.notes(fromAtomFeed: atom, tag: "ios15.4-v1.16-3-b140"),
           "1.16-3\n\n- 修复 & 优化\n- 第二项")
    expect("atom notes fall back to first entry",
           MinisUpdateSourceParsing.notes(fromAtomFeed: atom, tag: "ios15.4-v9.9-9-b999"),
           "1.16-3\n\n- 修复 & 优化\n- 第二项")
    expect("empty atom is nil", MinisUpdateSourceParsing.notes(fromAtomFeed: "<feed/>", tag: "x"), nil)
    // [batch23-A] changelog section fallback
    let changelog = "# Changelog\n\n## 1.16-3\n- 新修复\n\n## 1.16-2\n- 旧修复\n"
    expect("changelog section", MinisUpdateSourceParsing.notes(fromChangelog: changelog, version: v3), "- 新修复")
    expect("changelog missing version is nil",
           MinisUpdateSourceParsing.notes(fromChangelog: changelog, version: MinisDisplayVersion.parse("1.16-9")!), nil)
    // [batch23-A] failure reminder budget: 2/day, next day resets
    var d = AutoCheckFailureBudget.decide(storedDay: nil, storedCount: 0, today: "2027-01-03")
    expect("budget first failure reminds", String(d.remind && d.count == 1), "true")
    d = AutoCheckFailureBudget.decide(storedDay: d.day, storedCount: d.count, today: "2027-01-03")
    expect("budget second failure reminds", String(d.remind && d.count == 2), "true")
    d = AutoCheckFailureBudget.decide(storedDay: d.day, storedCount: d.count, today: "2027-01-03")
    expect("budget third failure silent", String(!d.remind && d.count == 2), "true")
    d = AutoCheckFailureBudget.decide(storedDay: d.day, storedCount: d.count, today: "2027-01-04")
    expect("budget resets next day", String(d.remind && d.count == 1 && d.day == "2027-01-04"), "true")
    print("ALL PASS")
    """
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("update-version-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let main = tmp.appendingPathComponent("main.swift")
    let bin = tmp.appendingPathComponent("bin")
    try? harness.write(to: main, atomically: true, encoding: .utf8)
    func run(_ exe: String, _ args: [String]) -> (Int32, String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        try? p.run(); p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
    let (cc, ccOut) = run("/usr/bin/xcrun", ["swiftc", main.path, "-o", bin.path])
    if cc != 0 {
        print(ccOut)
        check("MinisDisplayVersion compiles standalone", false)
    } else {
        let (rc, out) = run(bin.path, [])
        print(out)
        check("version parse/order assertions", rc == 0 && out.contains("ALL PASS"))
    }
} else {
    check("MinisDisplayVersion slice found", false)
}

// MARK: - [2] source guards

let versionXC = source("Configs/Version.xcconfig")
check("Version.xcconfig is the single source (1.16-N)",
      versionXC.contains("MINIS_MARKETING_VERSION = 1.16-")
        && versionXC.contains("MINIS_BUILD_NUMBER = ")
        && versionXC.contains("MARKETING_VERSION = $(MINIS_MARKETING_VERSION)")
        && versionXC.contains("CURRENT_PROJECT_VERSION = $(MINIS_BUILD_NUMBER)")
        && versionXC.contains("MINIS_DISPLAY_VERSION = $(MINIS_MARKETING_VERSION)"))
check("Base.xcconfig includes Version + optional provider customization",
      source("Configs/Base.xcconfig").contains("#include \"Version.xcconfig\"")
        && source("Configs/Base.xcconfig").contains("#include? \"ProviderCustomization.xcconfig\""))
let pbx = source("Minis.xcodeproj/project.pbxproj")
check("no per-target 1.16 marketing override left",
      !pbx.contains("MARKETING_VERSION = 1.16"))
check("project base configuration is Base.xcconfig",
      pbx.components(separatedBy: "baseConfigurationReference = B21D00000000000000000001").count == 4)

let workflow = repoSource(".github/workflows/build-ios15-ipa.yml")
check("workflow reads Version.xcconfig",
      workflow.contains("src/ios/Configs/Version.xcconfig"))
check("IPA filename carries the version",
      workflow.contains("Minis-${MINIS_VERSION}-ios15.4-unsigned.ipa"))
check("Release tag carries the version",
      workflow.contains("ios15.4-v${MINIS_VERSION}-b${RUN_NUMBER}"))
check("Release title carries the version",
      workflow.contains("移植版 ${MINIS_VERSION}（build ${RUN_NUMBER}）"))
// [batch22-D] MARKETING already IS 1.16-2: the workflow must not append
// -BUILD_NO again (that would name everything 1.16-2-2), must accept
// the hyphen form, must assert revision == build number, and must
// verify the built app's CFBundleShortVersionString equals it.
check("workflow treats marketing as the full version",
      workflow.contains("VERSION=\"${MARKETING}\"")
        && !workflow.contains("VERSION=\"${MARKETING}-${BUILD_NO}\"")
        && workflow.contains("REVISION=\"${MARKETING##*-}\"")
        && workflow.contains("[ \"$APP_MARKETING\" != \"$MINIS_VERSION\" ]"))

let about = source("Views/Settings/AboutView.swift")
check("About shows display version + toggle + manual check",
      about.contains("MinisDisplayVersion.current.description")
        && about.contains("Auto Check for Updates")
        && about.contains("checkManually()")
        && about.contains("UpdatePopupOverlay(origin: .manual)"))
check("main page hosts the automatic popup",
      source("MinisApp.swift").contains("UpdatePopupOverlay(origin: .automatic)")
        && source("MinisApp.swift").contains("checkOnLaunchIfNeeded()"))
check("checker primary source is unrated web redirect + atom",
      checker.contains("/releases/latest")
        && checker.contains("releases.atom")
        && checker.contains("willPerformHTTPRedirection"))
check("checker falls back to REST API on web failure",
      checker.contains("api.github.com/repos/make95/OpenMinis/releases/latest")
        && checker.contains("fetchLatestUpdateViaAPI"))
check("constructed IPA name matches workflow rule",
      checker.contains("Minis-\\(version)-ios15.4-unsigned.ipa"))
check("TrollStore install via apple-magnifier asset link",
      checker.contains("apple-magnifier") && checker.contains("com.opa334.TrollStore"))
check("TrollStore detection covers Lite + installed-apps scan",
      checker.contains("com.opa334.TrollStoreLite")
        && checker.contains("allInstalledApplications")
        && checker.contains("applicationProxyForIdentifier:"))
check("automatic failure reminders budgeted, manual not",
      checker.contains("AutoCheckFailureBudget")
        && checker.contains("consumeAutoFailureReminderBudget")
        && checker.components(separatedBy: "consumeAutoFailureReminderBudget()").count == 2)
check("About update footer has no repo address",
      !about.contains("make95/OpenMinis once at launch")
        && about.contains("checks for the latest version once at launch"))

let xcstrings = source("Localizable.xcstrings")
for wording in ["自动检测更新", "检测更新", "暂不更新", "马上更新",
                "检测更新失败请手动检测", "检测失败:请重试一次或检测网络后再试",
                "app已是最新版本"] {
    check("localized wording: \(wording)", xcstrings.contains(wording))
}

// MARK: - [3] [batch22-D] session picker shows AI interfaces only

let picker = source("Views/Providers/UnifiedModelPicker.swift")
let sessionPicker = source("Views/Providers/SessionModelPicker.swift")
check("session picker opts into aiOnly, voice factories do not",
      sessionPicker.contains("aiOnly: true")
        && !picker.contains("aiOnly: true"))
check("aiOnly hides voice-only providers + system voice",
      picker.contains("ProviderVendorIdentity.isVoiceOnly(baseURL: $0.effectiveCustomBaseURL)")
        && picker.contains("VoiceProviderResolver.isSystemEntry($0.providerInstanceId)"))
check("aiOnly hides voice input/output groups",
      picker.contains("store.voiceInputGroupId")
        && picker.contains("store.voiceOutputGroupId")
        && picker.contains("displayedMemberEntryIds"))

print(failures == 0 ? "ALL PASS" : "\(failures) FAILURES")
exit(failures == 0 ? 0 : 1)
