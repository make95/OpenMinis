#!/usr/bin/env swift
// [batch23-C] Streaming overlap, third recurrence: thinking bar / tool
// capsules / body text interleaved in a running session.
//
// batch22-B closed the refusals that froze a streaming TEXT cell short.
// The remaining失效点 were structural, not parametric:
//   * MessageListLayout's coalesced re-flow excluded streaming cells,
//     trusting the 100ms flush — browse mode throttles that flush to
//     3s and a chunk landing before a tool pause produces no flush at
//     all, so following rows kept stale y positions indefinitely;
//   * every shortfall check required the text view to have MEASURED
//     the new chunk (fingerprint match) — an unmeasured big chunk was
//     waved through everywhere, and thinking/tool rows (no markdown
//     view) had no validation at all;
//   * the text-view correction cleared the cell cache but never the
//     layout's heightCache, so prepare() restacked from the stale
//     height and UIKit need not re-ask PLAF at an unchanged frame;
//   * bounded retries were lifetime caps per stable signature — five
//     refusals during a content pause exhausted them forever;
//   * stream-end settle was skipped mid-scroll with no re-arm.
//
// Fixes pinned here: large streaming deltas re-flow, a display-time
// visible-frame audit (overlap / short / unmeasured) at flush, browse
// throttle, stream-end and settle, measured heights written into the
// layout cache, and retry budgets that refill.
//
// Source guards only — the layout behaviour itself needs a device.
//
// Run: swift Batch23CStreamingOverlapTests.swift   (needs swiftc)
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
func code(_ s: String) -> String {
    s.split(separator: "\n", omittingEmptySubsequences: false)
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
}

let layout = code(source("Agent/MessageList/MessageListLayout.swift"))
let infra = code(source("Agent/MessageList/MessageListInfrastructure.swift"))
let streaming = code(source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Streaming.swift"))
let settle = code(source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+ScrollViewDelegate.swift"))
let cellSizing = code(source("Views/Chat/Markdown/TextKit/SelectableMarkdownTextView+CellSizing.swift"))
let tvLayout = code(source("Views/Chat/Markdown/TextKit/SelectableMarkdownTextView+Layout.swift"))

print("[1] Large streaming growth re-flows following rows")
check("streaming large-delta predicate exists",
      layout.contains("let streamingLargeDelta = isStreamingCell(index) && abs(delta) > 30"))
check("re-flow no longer blanket-excludes streaming cells",
      layout.contains("!isStreamingCell(index) || streamingLargeDelta"))
check("small per-token deltas keep the exclusion (threshold present)",
      layout.contains("abs(delta) > 30"))

print("[2] Visible-frame audit covers overlap, short and unmeasured rows")
check("audit function exists with all three signals",
      streaming.contains("func auditVisibleCellFrames(reason: String)")
      && streaming.contains("let overlap = prevFrame.maxY - cell.frame.minY")
      && streaming.contains("textHeight > cell.bounds.height + 8")
      && streaming.contains("hostedMarkdownUnmeasuredGrowth(in: cell) > 200"))
check("audit is not restricted to streaming-range rows",
      !streaming.contains("for ip in cv.indexPathsForVisibleItems where layout.isStreamingCell(ip.item)"))
check("audit clears both height layers and re-flows",
      streaming.contains("layout.invalidateHeight(at: item)")
      && streaming.contains("clearCachedHeight()")
      && streaming.contains("[FrameAudit]"))
check("audit defers while tracking/decelerating instead of dropping",
      streaming.contains("let deferred = cv.isTracking || cv.isDecelerating")
      && streaming.contains("guard !deferred else { return }"))
check("audit runs at flush, browse-throttle, stream-end and settle",
      streaming.contains("auditVisibleCellFrames(reason: \"stream-flush\")")
      && streaming.contains("auditVisibleCellFrames(reason: \"browse-throttle\")")
      && streaming.contains("auditVisibleCellFrames(reason: \"stream-end\")")
      && settle.contains("auditVisibleCellFrames(reason: \"settle\")"))
check("browse-throttle probe is rate-limited",
      streaming.contains("now.timeIntervalSince(lastFrameAuditTime) > 0.5"))

print("[3] Unmeasured big chunk cannot validate a stale cache")
check("PLAF cache validation treats >200 unmeasured chars as stale",
      infra.contains("tv.textStorage.length > tv.lastSizedStorageLen + 200"))

print("[4] Measured height is written into the layout cache")
check("layout write helper exists and is growth-only",
      cellSizing.contains("func writeMeasuredHeightToLayout(_ measuredHeight: CGFloat)")
      && cellSizing.contains("guard needed > held + 0.5 else { return }")
      && cellSizing.contains("layout.setMeasuredHeight(needed, at: ip.item)"))
check("commit path writes on growth",
      cellSizing.contains("if delta > 0 {\n            writeMeasuredHeightToLayout(newHeight)"))
check("debt/mismatch corrections carry the measured height",
      cellSizing.contains("applyCellCorrection(measuredHeight: measuredHeight)")
      && cellSizing.contains("applyCellCorrection(measuredHeight: newHeight)"))
check("correction without a measurement drops the layout entry",
      cellSizing.contains("layout.invalidateHeight(at: ip.item)"))

print("[5] Retry budgets refill instead of expiring forever")
check("cell-frame mismatch budget refills after a quiet window",
      cellSizing.contains("if cellMismatchAttempts >= 5, now - lastCellMismatchAttemptTime > 5"))
check("overflow heal budget refills after a quiet window",
      tvLayout.contains("if cellOverflowHealAttempts >= 5, now - lastCellOverflowHealAttemptTime > 5"))
check("frame audit budget refills after a quiet window",
      streaming.contains("if frameAuditAttempts >= 5, now - frameAuditLastAttemptTime > 5"))
check("attempts remain bounded within a window",
      cellSizing.contains("cellMismatchAttempts < 5")
      && tvLayout.contains("cellOverflowHealAttempts < 5")
      && streaming.contains("frameAuditAttempts < 5"))

print(failures == 0 ? "ALL PASSED" : "❌ \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
