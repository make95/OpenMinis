#!/usr/bin/env swift
// [batch22-B] Streaming big-chunk overlap + composer attachment strip.
//
// Field report: in a running session a large chunk of text suddenly
// appears and the rows overlap, recovering only once the text fills the
// screen. The correction chain had several one-way refusals, each of
// which froze SelfSizingCell's unbounded same-width height cache at the
// pre-chunk height while the text drew over the following rows:
//   * invalidateCellSizeIfNeeded dropped corrections (no width, re-entry
//     guard) with no debt recorded;
//   * the fingerprint / stable-height branches never compared the
//     measured text height against the host cell's frame;
//   * the batch-14 overflow heal trusted usedRect (frame-bounded, so a
//     not-yet-laid-out tail reports no overflow) and suppressed itself
//     permanently after one attempt per signature;
//   * SelfSizingCell's cache/seed short-circuits never validated against
//     the hosted text's own measured height, the broad cache did not
//     check the width it was measured at, and prepareForReuse kept the
//     previous occupant's seed/content key;
//   * the streaming flush invalidated layout but never cleared a
//     provably frozen streaming cell.
//
// Also: the composer's attachment strip on iOS 15 was a vertical stack
// (one chip row per pick, burying the conversation); it is now a single
// horizontally scrolling row, and the preview sheet is owned by the
// whole strip on both layout branches.
//
// Source guards only — the layout behaviour itself needs a device.
//
// Run: swift Batch22BStreamingOverlapTests.swift   (needs swiftc)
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

let cellSizing = code(source("Views/Chat/Markdown/TextKit/SelectableMarkdownTextView+CellSizing.swift"))
let layout = code(source("Views/Chat/Markdown/TextKit/SelectableMarkdownTextView+Layout.swift"))
let infra = code(source("Agent/MessageList/MessageListInfrastructure.swift"))
let streaming = code(source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Streaming.swift"))
let bar = code(source("Views/Chat/ChatInputBar.swift"))

print("[1] Corrections are owed, never dropped")
check("a debt recorder exists and arms the backstop",
      cellSizing.contains("func oweCellCorrection(reason: String)")
      && cellSizing.contains("deferredCorrectionPending = true\n        armDeferredRemeasureBackstop()"))
check("no-width refusal owes a correction",
      cellSizing.contains("oweCellCorrection(reason: \"no text container width\")"))
check("re-entry refusal owes one when storage moved",
      cellSizing.contains("if textStorage.length != lastSizedStorageLen")
      && cellSizing.contains("oweCellCorrection(reason: \"re-entry guard, storage moved\")"))

print("[2] Measured height is checked against the cell frame")
check("shortfall helper compares measured height to cell bounds",
      cellSizing.contains("func hostCellShortfall(measuredHeight: CGFloat) -> CGFloat?")
      && cellSizing.contains("let shortfall = measuredHeight + 4 - cell.bounds.height"))
check("fingerprint branch checks the frame before waving through",
      cellSizing.contains("correctHostCellShortfallIfNeeded(measuredHeight: lastComputedHeight)"))
check("stable-height branch checks the frame",
      cellSizing.contains("correctHostCellShortfallIfNeeded(measuredHeight: newHeight)"))
check("mismatch retries are bounded",
      cellSizing.contains("cellMismatchAttempts < 5"))

print("[3] Overflow heal cannot be blind or one-shot")
check("heal also trusts the measured height, not only usedRect",
      layout.contains("contentBottom = max(contentBottom, lastComputedHeight)"))
check("heal retries are bounded and timed",
      layout.contains("cellOverflowHealAttempts < 5")
      && layout.contains("now - lastCellOverflowHealAttemptTime > 0.6"))
check("heal keeps the measured height and owes via the debt flag",
      !layout.contains("self.lastComputedHeight = 0")
      && layout.contains("self.deferredCorrectionPending = true"))

print("[4] Cell cache validates against hosted content")
check("streaming cache validation exists",
      infra.contains("func hostedMarkdownExceedsCachedHeight(_ height: CGFloat) -> Bool")
      && infra.contains("layout.isStreamingCell(indexPath.item)"))
check("top cache, seed and broad cache all validate",
      infra.components(separatedBy: "!hostedMarkdownExceedsCachedHeight(").count - 1 == 3)
check("broad cache checks the measured width",
      infra.contains("let cachedW = lastComputedWidth,\n           abs(layoutAttributes.size.width - cachedW) < 1,\n           abs(layoutAttributes.size.width - attrs.size.width) < 1,"))
check("reuse clears seed and content key",
      infra.contains("seededHeight = nil\n        seededWidth = nil\n        contentKey = nil"))
check("streaming flush clears provably frozen cells",
      streaming.contains("Self.hostedMarkdownHeight(in: cell)")
      && streaming.contains("layout.invalidateHeight(at: ip.item)\n                    cell.clearCachedHeight()"))

print("[5] Attachment strip is one horizontal row on iOS 15")
let gridStart = bar.range(of: "struct InputAttachmentGridView: View {")
let gridEnd = bar.range(of: "struct AttachmentPreviewTarget")
let grid = (gridStart != nil && gridEnd != nil)
    ? String(bar[gridStart!.lowerBound..<gridEnd!.lowerBound]) : ""
check("fallback scrolls horizontally in an HStack",
      grid.contains("ScrollView(.horizontal, showsIndicators: false)")
      && grid.contains("HStack(alignment: .top, spacing: 8)"))
check("no vertical stack of chips remains in the grid",
      !grid.contains("VStack(alignment: .leading, spacing: 8)"))
check("the strip owns exactly one preview sheet for both branches",
      grid.components(separatedBy: ".sheet(").count - 1 == 1)

print(failures == 0 ? "ALL PASSED" : "❌ \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
