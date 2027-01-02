// Tests for [batch22-C]: voice settings UI de-duplication.
//
// The provider settings page and the voice service page used to repeat
// each other: quota & rewards on both (twice on the Fish voice page),
// a "Models" list mixing official speech models with the user's added
// voices, Add Custom Voice on both, the shared-key section on both,
// and links to each other that nested endlessly. These guards pin the
// unified layout:
//
//   [1] quota & rewards: one section, on the voice page, same position
//       for every voice interface; the Fish rewards link rides in it
//   [2] added voices: one list ("Added Voices") with hide/show/delete;
//       the provider page's Models list is chat models only
//   [3] Add Custom Voice: voice page only (provider page keeps it only
//       as the way back in when no voice entries remain)
//   [4] no nesting: each page hides its link to the other when it was
//       pushed from there
//   [5] model test / picker rows: name first, id in small type beside it
//   [6] voice-pack import entrance untouched
//
// Standalone: `swift VoiceSettingsDedupTests.swift` from this directory.
import Foundation

var failures = 0
func check(_ label: String, _ ok: Bool, _ detail: String = "") {
    print(ok ? "  ✅ \(label)" : "  ❌ \(label) \(detail)")
    if !ok { failures += 1 }
}
let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
func source(_ rel: String) -> String {
    (try? String(contentsOf: ios.appendingPathComponent(rel), encoding: .utf8)) ?? ""
}
func count(_ s: String, _ needle: String) -> Int {
    s.components(separatedBy: needle).count - 1
}

let shadow = source("Views/Providers/ShadowVoiceProviderDetailView.swift")
let detail = source("Views/Providers/ProviderInstanceDetailView.swift")
let vendor = source("Views/Providers/VoiceServiceVendorSections.swift")
let quota = source("Views/Providers/ProviderQuotaSection.swift")
check("shipping sources found",
      !shadow.isEmpty && !detail.isEmpty && !vendor.isEmpty && !quota.isEmpty)

print("[1] quota & rewards once, on the voice page")
check("no second credits section in the vendor sections",
      !vendor.contains("VoiceVendorCreditsSection")
      && !vendor.contains("fishCredit(")
      && !vendor.contains("deepgramBalance("))
check("voice page: one quota section, titled Credits & Rewards, with the rewards link",
      count(shadow, "ProviderQuotaSection(instance: instance, consoleURL:") == 1
      && shadow.contains("headerTitle: AppLocalized(\"Credits & Rewards\"")
      && shadow.contains("rewardsURL: voiceServiceVendor?.rewardsURL"))
check("provider page: quota hidden when a voice page exists",
      detail.contains("if !hasVoiceServicePage(instance) {\n                ProviderQuotaSection"))
check("rewards row lives inside the quota section",
      quota.contains("VoiceRewardsLinkRow(url: rewardsURL)")
      && quota.contains("Open Official Check-in / Rewards Page"))

print("[2] added voices once, with hide/show")
check("voice page lists Added Voices including hidden ones",
      shadow.contains("AppLocalized(\"Added Voices\"")
      && shadow.contains("includeHidden: true")
      && shadow.contains("VoiceUserVoices.setHidden("))
check("hide/show applies to every entry with the voice id",
      vendor.contains("static func setHidden(")
      && vendor.contains("other.baseModel.id == entry.baseModel.id"))
check("provider Models list excludes voice entries (chat-audio models stay)",
      detail.contains("!$0.baseModel.isVoiceCandidate")
      && detail.contains("VoiceRole.openRouterChatAudioModels.contains"))
check("voice-only Models section goes away with a voice page",
      detail.contains("if !listedModelEntries(instance).isEmpty || !hasVoiceServicePage(instance)"))

print("[3] Add Custom Voice once")
check("voice page keeps the entry",
      shadow.contains("showAddCustomVoice = true"))
check("provider page keeps it only without a voice page",
      detail.contains("if !isVoiceOnlyInstance(instance) || !hasVoiceServicePage(instance)"))

print("[4] no endless nesting")
check("voice page hides provider-settings link when pushed from there",
      shadow.contains("var openedFromProviderSettings = false")
      && shadow.contains("if !openedFromProviderSettings {"))
check("provider page hides voice link when pushed from the voice page",
      detail.contains("var openedFromVoiceService = false")
      && detail.contains("&& !openedFromVoiceService {"))
check("each cross-link marks its origin",
      shadow.contains("openedFromVoiceService: true")
      && detail.contains("openedFromProviderSettings: true")
      && vendor.contains("openedFromVoiceService: true"))

print("[5] model rows: name first, id small beside it")
check("shared name resolver + label",
      vendor.contains("enum VoiceModelDisplayName")
      && vendor.contains("private struct VoiceModelNameLabel"))
check("availability test row uses it",
      vendor.contains("VoiceModelDisplayName.name(\n                            for: id, vendor: vendor,"))
check("known Fish model names present",
      vendor.contains("\"s3-pro\": \"Fish S3 Pro\"")
      && vendor.contains("\"drama-3\": \"Fish Audio: Drama 3\""))

print("[6] import untouched")
check("voice-pack import entrance still in the library section",
      vendor.contains("VoiceFilePicker.present(types: [.json])")
      && vendor.contains("ImportedVoicePackView(instanceId: instanceId, vendor: vendor, pack: pack)"))

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
