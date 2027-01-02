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

print(failures == 0 ? "ALL PASS" : "\(failures) FAILURES")
exit(failures == 0 ? 0 : 1)
