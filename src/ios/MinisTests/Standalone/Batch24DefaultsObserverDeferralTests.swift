#!/usr/bin/env swift
// [batch24] Defaults-observer re-entrancy hotfix (1.16-4).
//
// 1.16-2 cold-launch crash loop: StyledTextLayoutDelegate.sizeThatFits
// -> NSAttributedString.boundingRect -> NSTypesetter dispatch_once ->
// NSUserDefaults registerDefaults -> SessionLockStore's
// didChangeNotification observer synchronously objectWillChange.send()
// -> GraphHost.flushTransactions re-entered mid-measurement -> AG
// precondition_failure. didChangeNotification is delivered inline on
// the writer's stack, so NO defaults observer may publish / write
// @Published synchronously; all four defer to the next runloop turn,
// coalesced. Source guards (the graph crash itself needs a device).
//
// Run: swift Batch24DefaultsObserverDeferralTests.swift
import Foundation

var failures = 0
func check(_ label: String, _ cond: Bool) {
    print(cond ? "  ✅ \(label)" : "  ❌ \(label)")
    if !cond { failures += 1 }
}
let iosRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
func source(_ rel: String) -> String {
    (try? String(contentsOf: iosRoot.appendingPathComponent(rel), encoding: .utf8)) ?? ""
}
/// The observer registration: a fixed window from the notification
/// name, covering the addObserver call and its closure (the next
/// observer / declaration starts beyond it in all four files).
func observerBlock(_ s: String) -> String {
    guard let a = s.range(of: "forName: UserDefaults.didChangeNotification")
    else { return "" }
    let end = s.index(a.lowerBound, offsetBy: 260, limitedBy: s.endIndex) ?? s.endIndex
    return String(s[a.lowerBound..<end])
}

let lock = source("Agent/Session/SessionLockStore.swift")
let floating = source("Views/Chat/AIChatView/Floating/FloatingWindowStore.swift")
let alwaysOn = source("Agent/Chat/AlwaysOnController.swift")
let lifecycle = source("Agent/Chat/ChatLifecycleSupport.swift")

print("[1] SessionLockStore: observer never publishes synchronously")
let lockBlock = observerBlock(lock)
check("observer schedules the deferred publish",
      lockBlock.contains("scheduleDefaultsChangePublish()"))
check("observer does not send synchronously",
      !lockBlock.contains("objectWillChange.send()"))
check("scheduler coalesces and hops to next runloop turn",
      lock.contains("guard !defaultsChangePublishScheduled else { return }")
      && lock.contains("DispatchQueue.main.async"))
check("flag clears before send (subscriber writes reschedule, not recurse)",
      lock.range(of: "defaultsChangePublishScheduled = false")!.lowerBound
        < lock.range(of: "self.objectWillChange.send()")!.lowerBound)
check("app-lock setters defer instead of synchronous send",
      lock.components(separatedBy: "scheduleDefaultsChangePublish()").count - 1 >= 3)

print("[2] Other defaults observers defer the same way")
let floatBlock = observerBlock(floating)
check("FloatingWindowStore observer schedules, never checks inline",
      floatBlock.contains("scheduleSettingsMayHaveChanged()")
      && !floatBlock.contains("settingsMayHaveChanged() }"))
check("FloatingWindowStore scheduler coalesces + async",
      floating.contains("guard !settingsChangeCheckScheduled else { return }")
      && floating.contains("DispatchQueue.main.async"))
let aoBlock = observerBlock(alwaysOn)
check("AlwaysOnController observer schedules, never refreshes inline",
      aoBlock.contains("scheduleDefaultsRefresh()")
      && !aoBlock.contains("refresh(reason:"))
check("AlwaysOnController scheduler coalesces + async, keeps defaults reason",
      alwaysOn.contains("guard !defaultsRefreshScheduled else { return }")
      && alwaysOn.contains("c.refresh(reason: \"defaults\")"))
let keepBlock = observerBlock(lifecycle)
check("KeepScreenAwakeController observer schedules, never refreshes inline",
      keepBlock.contains("scheduleDefaultsRefresh()")
      && !keepBlock.contains("refresh(reason:"))
check("KeepScreenAwakeController scheduler coalesces + async",
      lifecycle.contains("guard !defaultsRefreshScheduled else { return }")
      && lifecycle.contains("c.refresh(reason: \"defaults\")"))

print("[3] Version single source is 1.16-4 / build 4")
let version = source("Configs/Version.xcconfig")
check("MINIS_MARKETING_VERSION = 1.16-4",
      version.contains("MINIS_MARKETING_VERSION = 1.16-4"))
check("MINIS_BUILD_NUMBER = 4",
      version.contains("MINIS_BUILD_NUMBER = 4"))


print("[4] Session system text localises at display (batch24 supplement)")
let appLoc = source("Shared/AppLocalization.swift")
let msgViews = source("Views/Chat/ChatMessageViews.swift")
let footer = source("Agent/MessageList/CollectionViewMessageListV3/Cells/BridgedAssistantFooterV3.swift")
let searchUnits = source("Agent/Chat/ChatSearchUnits.swift")
check("ChatSystemText covers provider/compaction/tool-title text",
      appLoc.contains("enum ChatSystemText")
      && appLoc.contains("Already compacted up to this point.")
      && appLoc.contains("View app screenshot")
      && appLoc.contains("Original error"))
check("divider/system/error rows render through ChatSystemText",
      msgViews.components(separatedBy: "ChatSystemText.localized").count - 1 >= 3
      && footer.contains("ChatSystemText.localized(error)"))
check("fallback reasons + tool capsule titles localise",
      searchUnits.contains("displayReasons.map(ChatSystemText.localized)")
      && searchUnits.contains("ChatSystemText.localizedToolTitle(summary)"))

print("[5] FineVoice subtitle search + Chinese titles + prompts")
let catalog = source("Providers/Voice/VoiceVendorCatalog.swift")
let sections = source("Views/Providers/VoiceServiceVendorSections.swift")
check("FineVoice never sends server keyword; local filter always on",
      sections.contains("keyword: nil,")
      && sections.contains("vendor.searchesLocally || vendor == .fineVoice")
      && sections.contains("catalogItemMatches"))
check("matcher covers all fields with synonyms",
      catalog.contains("static func catalogItemMatches")
      && catalog.contains("\"温柔\": [\"warm\"")
      && catalog.contains("item.originalTitle"))
check("derived Chinese title keeps vendor name small",
      catalog.contains("fineVoiceDerivedChineseTitle")
      && sections.contains("item.originalTitle"))
check("every library has a search prompt hint",
      sections.contains("var searchPrompt")
      && sections.contains("prompt: vendor.searchPrompt")
      && sections.contains("gentle female voice"))


print("[6] Compact Messages tap feedback")
let compaction = source("Agent/Chat/AIChatViewModel+Compaction.swift")
check("synchronous pending gate + toast on repeat tap",
      compaction.contains("compactStartPending = true")
      && compaction.contains("guard !isCompacting, !compactStartPending"))
check("status row before async boundary resolution, failures land in it",
      compaction.contains("scrollToBottomSignal.send()")
      && compaction.contains("func fail(_ canonicalReason: String)"))

print("[7] In-progress session overlap self-heal")
let streaming = source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Streaming.swift")
let snapshotSrc = source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Snapshot.swift")
let infra = source("Agent/MessageList/MessageListInfrastructure.swift")
let setup = source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Setup.swift")
check("trailing audit armed on snapshot apply + skip + appear",
      streaming.contains("func scheduleVisibleFrameAudit")
      && snapshotSrc.components(separatedBy: "scheduleVisibleFrameAudit(reason:").count - 1 >= 2
      && infra.contains("onViewDidAppear?()")
      && setup.contains("scheduleVisibleFrameAudit(reason: \"view-did-appear\""))
check("audit sees residue/duplicate/hosted-overflow/frame-mismatch",
      streaming.contains("stale visible cell with no indexPath")
      && streaming.contains("duplicate visible cells")
      && streaming.contains("hostedContentOverflow")
      && streaming.contains("frame-mismatch"))
check("correction escalates reconfigure -> reload, then rechecks",
      streaming.contains("snap.reconfigureItems(reconfigure)")
      && streaming.contains("cv.reloadData()")
      && streaming.contains("audit-recheck")
      && streaming.contains("frameAuditRechecks < 6"))

print(failures == 0 ? "ALL PASS" : "\(failures) FAILURES")
exit(failures == 0 ? 0 : 1)
