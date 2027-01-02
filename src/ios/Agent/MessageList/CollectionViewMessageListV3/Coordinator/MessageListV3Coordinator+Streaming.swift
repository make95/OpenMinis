//
//  MessageListV3Coordinator+Streaming.swift
//  Minis - V3 chat message list (Agent/MessageList/CollectionViewMessageListV3)
//
//  Subscription to the streaming (last) message: coalesced layout flushes,
//  pending snapshot flush, coalesced scroll scheduling.
//
//  Seam: one `extension CollectionViewMessageListV3.Coordinator`. Members keep
//  the 8-space indent of the class body they came from, so text searches and
//  the source-pinning tests in MinisTests/Standalone still match. Stored state
//  is declared in MessageListV3Coordinator.swift (search "Stored state of
//  +Streaming" there, or the prelude at the top of the class).
//
//  File map and split rules: CollectionViewMessageListV3.swift (this folder).
//

import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

extension CollectionViewMessageListV3.Coordinator {

        // MARK: - Streaming Subscription

        func subscribeToLastMessage(_ message: ChatMessage?) {
            guard let message, message.id != lastMessageId else { return }
            lastMessageId = message.id
            lastMessageSub?.cancel()
            lastMessageBlockCountSub?.cancel()

            guard vm?.isProcessing == true else { return }

            // Watch objectWillChange for content updates (text streaming)
            lastMessageSub = message.objectWillChange
                .receive(on: DispatchQueue.main)
                .sink { [weak self, weak message] _ in
                    guard let self else { return }
                    guard self.vm?.isProcessing == true else {
                        // [DIAG-SUB-END] Streaming ended — this is the last
                        // objectWillChange notification. Cancel subs and do final flush.
                        // If flushStreamingLayout() is throttled here, the pending
                        // work item fires later but no more objectWillChange comes,
                        // so it's the very last chance to invalidate layout.
                        AppLogger(category: "StreamDiag").info("[StreamSub] END — isProcessing=false, cancelling subs, final flush. pendingLayout=\(self.pendingStreamingLayout != nil) tracking=\(self.viewController?.collectionView?.isTracking ?? false) decel=\(self.viewController?.collectionView?.isDecelerating ?? false)")
                        self.lastMessageSub?.cancel()
                        self.lastMessageSub = nil
                        self.lastMessageBlockCountSub?.cancel()
                        self.lastMessageBlockCountSub = nil
                        self.flushStreamingLayout()
                        // [iOS15-port batch 13] Settle re-measure of the visible
                        // rows, iOS 15 only, and only while nothing is scrolling:
                        // a streaming cell is exempt from the height memo and its
                        // correction path is guarded by `deferSelfSizing` plus the
                        // fingerprint dedupe — both of which can REFUSE the
                        // correction while the reply is running, leaving
                        // `SelfSizingCell.lastComputedHeight` (an unbounded
                        // same-width cache) frozen at a mid-stream height. Nothing
                        // re-asks afterwards, so the finished reply keeps a
                        // clipped / overlapped row until the session is re-entered
                        // — and re-entering a session that is STILL running
                        // rebuilds nothing, which is exactly the reported
                        // "进行中会话排版错误，重进也不恢复". This is the one
                        // moment the content is final: drop the visible rows'
                        // cached heights so they self-size from the finished
                        // layout. Skipped mid-gesture because `invalidateLayout()`
                        // there is what pushes the streaming cell into other
                        // cells during deceleration (879ce867); the next layout
                        // pass after the scroll ends picks it up.
                        if MinisCompat.isLegacyRuntime {
                            let cv = self.viewController?.collectionView
                            if let cv, !cv.isTracking, !cv.isDecelerating {
                                self.viewController?.prewarmVisibleCellsAfterWidthChange()
                            }
                        }
                        // [batch23-C] Final frame audit: the settle
                        // re-measure above is skipped mid-scroll and
                        // nothing re-armed it, so a reply that ended
                        // while the user was scrolling kept its
                        // overlapped frames. The audit defers itself
                        // while tracking/decelerating and
                        // settleAfterInteraction re-runs it — one of
                        // the two always lands.
                        self.auditVisibleCellFrames(reason: "stream-end")
                        // [T-ios-tooluibatch-stuck-pending-snapshot] Terminal
                        // rescue for a snapshot deferred during a streaming-UI
                        // suspend window. While `streamingUIUpdatesSuspended` was
                        // true, the blocks.count sub (bind4b) only set
                        // `hasPendingSnapshot = true` without rebuilding the
                        // diffable snapshot, so blocks added during the suspend
                        // (e.g. tools 63–80 of a long agent loop) had no cells.
                        // flushStreamingLayout() above tries to flush it, but if
                        // it is still throttled (its trailing work item) OR the
                        // suspend overlapped this terminal tick, the pending
                        // snapshot could be stranded forever once these subs are
                        // cancelled (no further objectWillChange will arrive).
                        // Force one direct flush here — this fires exactly once
                        // at stream end, so there is no per-tick / large-data
                        // cost, and applySnapshot rebuilds from the authoritative
                        // current `messages`, so no row mix-up. No-op unless a
                        // snapshot is actually pending. Gated on NOT-suspended:
                        // applying a snapshot during an active session-transition
                        // suspend is exactly what the suspend guards against, so
                        // if we're still suspended we leave `hasPendingSnapshot`
                        // set for the resume path / next $messages apply to clear.
                        AppLogger(category: "PendingSnap").info("[PendingSnap] STREAM-END terminal rescue check — hasPendingSnapshot=\(self.hasPendingSnapshot) suspended=\(self.vm?.streamingUIUpdatesSuspended == true)")
                        if self.hasPendingSnapshot, self.vm?.streamingUIUpdatesSuspended != true {
                            self.flushPendingSnapshotIfNeeded(caller: "stream-end")
                        } else if self.hasPendingSnapshot {
                            // Still suspended at stream-end: cannot safely apply here.
                            // Left for the resume path; flag it so the freeze is traceable.
                            // [T-ios-scroll-suspend-leak] This is the key symptom line:
                            // content is written to DB but the UI is waiting on a
                            // suspend that must be released (scroll settle / foreground
                            // return / the new openSession clear) before it flushes.
                            AppLogger(category: "PendingSnap").warning("[PendingSnap] ⚠️ STREAM-END left pending (still suspended) — content in DB, UI frozen until suspend-resume (or next openSession clears it)")
                        }
                        return
                    }
                    self.flushStreamingLayout()
                }

            // Watch blocks.count → rebuild snapshot when new blocks appear
            lastMessageBlockCountSub = message.$blocks
                .map(\.count)
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .dropFirst()
                .sink { [weak self] count in
                    guard let self, let msgs = self.vm?.messages else { return }
                    if self.vm?.streamingUIUpdatesSuspended == true {
                        // [PendingSnap] Deferring snapshot rebuild while suspended;
                        // blocks added now (count) won't get cells until a flush.
                        AppLogger(category: "PendingSnap").info("[PendingSnap] DEFER blockCount=\(count) — suspended, set hasPendingSnapshot=true (was \(self.hasPendingSnapshot))")
                        self.hasPendingSnapshot = true
                        return
                    }
                    self.applySnapshot(messages: msgs, caller: "bind4b-blockCount")
                }
        }

        /// [T-rotate-scroll-jank] Re-run the snapshot pass after
        /// `MessageListLayout` dropped every width-dependent height (a settled
        /// rotation / split-view resize). With unchanged items that pass only
        /// re-seeds precalc / estimates and then skips the re-apply
        /// (`[SnapshotDiag] SKIP … items unchanged`), so nothing is reloaded
        /// or reconfigured. While streaming UI updates are suspended (a drag
        /// is in progress) a snapshot pass is exactly what the suspend guards
        /// against, so it is queued for the resume flush instead, which runs
        /// the same pass.
        func reseedHeightsAfterWidthPurge() {
            guard let vm else { return }
            if vm.streamingUIUpdatesSuspended {
                hasPendingSnapshot = true
                AppLogger(category: "CellSizing").info("[WidthPurge] reseed deferred — streaming UI suspended, queued for the resume flush")
                return
            }
            let start = CACurrentMediaTime()
            applySnapshot(messages: vm.messages, caller: "widthPurge-reseed")
            AppLogger(category: "CellSizing").info("[WidthPurge] reseeded \(vm.messages.count) messages in \(String(format: "%.1f", (CACurrentMediaTime() - start) * 1000))ms")
        }

        /// Flush any snapshot that was deferred while streaming UI updates were suspended.
        // fileprivate so updateUIViewController (struct, same file) can use it as
        // a backstop flush. [T-message-list-empty-on-foreground]
        func flushPendingSnapshotIfNeeded(caller: String = "?") {
            guard hasPendingSnapshot else { return }
            hasPendingSnapshot = false
            let blocks = vm?.messages.last(where: { $0.role == .assistant })?.blocks.count ?? -1
            // [T-ios-scroll-suspend-leak] Include blockCount + isProcessing so a
            // FLUSH can be matched against the DEFER that queued it — a DEFER with
            // no corresponding FLUSH (see the [SessionLoad] stale-suspend clear) is
            // the leak signature.
            AppLogger(category: "PendingSnap").info("[PendingSnap] FLUSH caller=\(caller) blockCount=\(blocks) isProcessing=\(vm?.isProcessing == true) — applying deferred snapshot")
            if let msgs = vm?.messages { applySnapshot(messages: msgs, caller: "flushPending(\(caller))") }
        }

        private func flushStreamingLayout() {
            // Check if a deferred snapshot can now be applied (sheet dismissed).
            flushPendingSnapshotIfNeeded(caller: "flushStreamingLayout")

            guard let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout else { return }

            // Adaptive throttle: 100ms when auto-scrolling (user watching),
            // 3s when user has scrolled away (reading earlier content).
            let interval: TimeInterval = scrollMode == .autoScrolling ? 0.1 : 3.0
            let now = Date()
            if now.timeIntervalSince(lastStreamingLayoutTime) < interval {
                // [batch23-C] Browse mode throttles this flush to 3s; a
                // big chunk landing in that window draws over the rows
                // below for seconds (and indefinitely if the stream then
                // pauses on a tool call, producing no further flush).
                // Probe the visible frames at most twice a second while
                // throttled — the audit is a subtree walk over visible
                // cells, no measurement — and let it correct a provable
                // overlap immediately instead of at the trailing edge.
                if scrollMode != .autoScrolling,
                   now.timeIntervalSince(lastFrameAuditTime) > 0.5 {
                    auditVisibleCellFrames(reason: "browse-throttle")
                }
                // Schedule a trailing fire so the final update isn't lost.
                if pendingStreamingLayout == nil {
                    let work = DispatchWorkItem { [weak self] in
                        self?.pendingStreamingLayout = nil
                        self?.doFlushStreamingLayout()
                    }
                    pendingStreamingLayout = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
                }
                return
            }
            pendingStreamingLayout?.cancel()
            pendingStreamingLayout = nil
            doFlushStreamingLayout()
        }

        /// Actually perform the streaming layout flush + scroll.
        private func doFlushStreamingLayout() {
            lastStreamingLayoutTime = Date()
            guard let layout = viewController?.messageListLayout else { return }
            // [batch22-B] Drop the frozen height of any visible streaming
            // cell whose hosted text has already measured itself taller
            // than the cell frame. `invalidateLayout()` alone re-asks
            // such a cell to self-size, but SelfSizingCell's unbounded
            // same-width cache answered with the pre-chunk height, so a
            // correction refused anywhere upstream (defer window,
            // re-entry guard, fingerprint) survived flush after flush
            // while the text drew over the following rows — the
            // "suddenly a big chunk, overlapping until it fills the
            // screen" report. The text view's own measurement is the
            // ground truth; only cells it provably outgrew are cleared,
            // so the normal flush pays no extra measure.
            // [batch23-C] Was: streaming cells only, markdown height
            // only. The screenshot geometry (body over thinking bar +
            // tool capsules) is a FRAME overlap between consecutive
            // rows, which that check cannot see when the short row is
            // a thinking/tool cell or the text view has not measured
            // the chunk yet. The audit covers all three signals for
            // every visible row.
            auditVisibleCellFrames(reason: "stream-flush")
            // Always invalidate layout — even during scrolling. The layout's
            // invalidationContext already skips contentOffsetAdjustment when
            // isTracking/isDecelerating, so this won't cause scroll jitter.
            // Skipping invalidation entirely caused text blocks that transitioned
            // from empty to non-empty (via streaming bypass) to stay at ~0 height.
            layout.invalidateLayout()

            if scrollMode == .autoScrolling {
                scheduleCoalescedScroll()
            }
        }

        /// [batch22-B] Tallest height a markdown text view inside `view`
        /// has measured for its CURRENT storage at its current width, or
        /// 0 when none has. The fingerprint checks keep a recycled
        /// view's stale measurement from condemning its new occupant.
        private static func hostedMarkdownHeight(in view: UIView) -> CGFloat {
            var tallest: CGFloat = 0
            if let tv = view as? SelectableMarkdownTextView,
               tv.window != nil,
               tv.lastSizedStorageLen == tv.textStorage.length,
               tv.bounds.width > 1,
               abs(tv.lastSizedWidth - tv.bounds.width) < 1 {
                tallest = tv.lastComputedHeight
            }
            for sub in view.subviews {
                tallest = max(tallest, hostedMarkdownHeight(in: sub))
            }
            return tallest
        }

        /// [batch24] Coalesced trailing frame audit. The batch23-C audit
        /// only ran on stream flush / stream end / scroll settle, so
        /// entering an in-progress session that then PAUSES (the reported
        /// case: reply waiting on a user_ask card) never audited the
        /// first frames at all — a transition/reuse overlap had no
        /// trigger left and only a restart cleared it. Snapshot applies
        /// and view-did-appear now arm this trailing audit; coalescing
        /// means a burst of applies audits once, after the last one,
        /// which is exactly the paused state that needs it.
        func scheduleVisibleFrameAudit(reason: String, delay: TimeInterval = 0.45) {
            pendingFrameAuditWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingFrameAuditWork = nil
                self.auditVisibleCellFrames(reason: reason)
            }
            pendingFrameAuditWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }

        /// [batch24] How far a cell's hosted content sticks out of the
        /// cell vertically (0 when contained). Covers non-markdown rows
        /// the text signals cannot see — a user_ask card (pure SwiftUI)
        /// whose hosting view kept a stale taller frame draws its lower
        /// half over the next row while every markdown check passes.
        /// Only direct content subviews: deeper views may legitimately
        /// be positioned by their own containers.
        private static func hostedContentOverflow(in cell: SelfSizingCell) -> CGFloat {
            var overflow: CGFloat = 0
            for sub in cell.contentView.subviews
            where !sub.isHidden && sub.alpha > 0.01 && sub.frame.height > 0 {
                overflow = max(overflow, sub.frame.maxY - cell.contentView.bounds.height)
                overflow = max(overflow, -sub.frame.minY)
            }
            return overflow
        }

        /// [batch23-C] Display-time frame audit: verify the visible rows
        /// as actually laid out, independent of which cache or refusal
        /// produced them. Three provable-mismatch signals, none of which
        /// measures anything:
        ///   1. consecutive visible cell frames overlap by >8pt (a grown
        ///      row whose neighbours were never re-flowed — the
        ///      thinking/tool/body interleave in the report);
        ///   2. a hosted markdown view has measured itself taller than
        ///      its cell (batch22-B's signal, now for every visible row,
        ///      not only streaming-range rows — a reply that just ended
        ///      or an earlier still-growing turn is outside the ranges);
        ///   3. a hosted markdown view's storage grew >200 chars past
        ///      its last measurement (unmeasured big chunk; the
        ///      fingerprint checks elsewhere all wave this through).
        /// Correction clears both height layers for the short rows and
        /// invalidates layout so prepare() restacks. Bounded per
        /// signature with a refilling budget (rate cap, not lifetime
        /// cap), and deferred while tracking/decelerating — settle and
        /// stream-end re-run it, so deferral cannot strand it.
        func auditVisibleCellFrames(reason: String) {
            lastFrameAuditTime = Date()
            guard let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout else { return }
            let ips = cv.indexPathsForVisibleItems.sorted()
            var problems: [String] = []
            var shortItems: [Int] = []
            // [batch24] Transition/reuse residue: a visible cell UIKit no
            // longer maps to an index path (or two cells mapping to the
            // same one) is a leftover layer drawing duplicate content —
            // the "same paragraph twice, second copy over the question
            // card" frame. No height correction removes it; it needs the
            // reconfigure/reload escalation below.
            var visibleItemCounts: [Int: Int] = [:]
            var hasStaleVisibleCell = false
            for cell in cv.visibleCells {
                if let ip = cv.indexPath(for: cell) {
                    visibleItemCounts[ip.item, default: 0] += 1
                } else if cell.window != nil, !cell.isHidden, cell.alpha > 0.01 {
                    hasStaleVisibleCell = true
                }
            }
            if hasStaleVisibleCell {
                problems.append("stale visible cell with no indexPath (transition/reuse residue)")
            }
            for (item, count) in visibleItemCounts where count > 1 {
                problems.append("duplicate visible cells idx=\(item) count=\(count)")
                if !shortItems.contains(item) { shortItems.append(item) }
            }
            var prevItem: Int?
            var prevFrame: CGRect = .zero
            for ip in ips {
                guard let cell = cv.cellForItem(at: ip) as? SelfSizingCell,
                      cell.bounds.height > 0 else { continue }
                if let prevItem, ip.item == prevItem + 1 {
                    let overlap = prevFrame.maxY - cell.frame.minY
                    if overlap > 8 {
                        problems.append("overlap idx\(prevItem)→\(ip.item) by \(String(format: "%.0f", overlap))pt (prevH=\(String(format: "%.0f", prevFrame.height)) y=\(String(format: "%.0f", cell.frame.minY)))")
                        if !shortItems.contains(prevItem) { shortItems.append(prevItem) }
                        if !shortItems.contains(ip.item) { shortItems.append(ip.item) }
                    }
                }
                let textHeight = Self.hostedMarkdownHeight(in: cell)
                if textHeight > cell.bounds.height + 8 {
                    problems.append("short idx=\(ip.item) cellH=\(String(format: "%.0f", cell.bounds.height)) textMeasured=\(String(format: "%.0f", textHeight))")
                    if !shortItems.contains(ip.item) { shortItems.append(ip.item) }
                } else if Self.hostedMarkdownUnmeasuredGrowth(in: cell) > 200 {
                    problems.append("unmeasured idx=\(ip.item) cellH=\(String(format: "%.0f", cell.bounds.height)) growthChars=\(Self.hostedMarkdownUnmeasuredGrowth(in: cell))")
                    if !shortItems.contains(ip.item) { shortItems.append(ip.item) }
                }
                // [batch24] Non-markdown hosted content (user_ask card)
                // overflowing its cell, and a cell frame that disagrees
                // with the layout's own attributes (stale frame never
                // re-applied after the transition).
                let overflow = Self.hostedContentOverflow(in: cell)
                if overflow > 8 {
                    problems.append("hosted-overflow idx=\(ip.item) by \(String(format: "%.0f", overflow))pt cellH=\(String(format: "%.0f", cell.bounds.height))")
                    if !shortItems.contains(ip.item) { shortItems.append(ip.item) }
                }
                if let attrs = layout.layoutAttributesForItem(at: ip),
                   abs(attrs.frame.minY - cell.frame.minY) > 8
                    || abs(attrs.frame.height - cell.frame.height) > 8 {
                    problems.append("frame-mismatch idx=\(ip.item) cellY=\(String(format: "%.0f", cell.frame.minY)) cellH=\(String(format: "%.0f", cell.frame.height)) layoutY=\(String(format: "%.0f", attrs.frame.minY)) layoutH=\(String(format: "%.0f", attrs.frame.height))")
                    if !shortItems.contains(ip.item) { shortItems.append(ip.item) }
                }
                prevItem = ip.item
                prevFrame = cell.frame
            }
            guard !problems.isEmpty else {
                frameAuditSignature = nil
                frameAuditAttempts = 0
                frameAuditRechecks = 0
                return
            }
            let signature = problems.joined(separator: "|")
            let now = CACurrentMediaTime()
            if signature == frameAuditSignature {
                if frameAuditAttempts >= 5, now - frameAuditLastAttemptTime > 5 {
                    frameAuditAttempts = 0
                }
                guard frameAuditAttempts < 5,
                      now - frameAuditLastAttemptTime > 0.6 else { return }
                frameAuditAttempts += 1
            } else {
                frameAuditSignature = signature
                frameAuditAttempts = 1
            }
            frameAuditLastAttemptTime = now
            let deferred = cv.isTracking || cv.isDecelerating
            AppLogger(category: "CellSizing").warning("[FrameAudit] reason=\(reason) attempt=\(frameAuditAttempts) mode=\(scrollMode == .autoScrolling ? "auto" : "browse") tracking=\(cv.isTracking) decel=\(cv.isDecelerating) deferSelfSizing=\(layout.deferSelfSizing) streamingRanges=\(layout.streamingCellRanges) :: \(problems.joined(separator: "; "))\(deferred ? " — DEFERRED to settle" : " — clearing + re-flow")")
            if deferred {
                // Re-arm instead of stranding: settle normally re-runs
                // the audit, but a paused stream may produce no settle.
                scheduleVisibleFrameAudit(reason: "audit-retry(\(reason))", delay: 0.8)
                return
            }
            // [batch24] Escalating correction. Clearing both height
            // layers + invalidateLayout (attempt 1) cannot heal a stale
            // hosting view, a duplicate/residue cell, or a frame UIKit
            // never re-applied — those survived every audit and needed
            // a restart. Attempt 2 reconfigures the problem rows and
            // their neighbours (fresh hosting configuration via
            // configureCell); attempt 3+ reconfigures every visible
            // row; a stale/duplicate cell at attempt 3+ additionally
            // reloads the collection view so residue cells are dropped
            // and visible cells rebuilt. Every correction re-arms a
            // recheck so recovery is verified, not assumed.
            let attempt = frameAuditAttempts
            let totalItems = dataSource?.snapshot().itemIdentifiers.count ?? 0
            var targetItems = Set(shortItems)
            if attempt >= 2 {
                for item in shortItems {
                    if item > 0 { targetItems.insert(item - 1) }
                    if item + 1 < totalItems { targetItems.insert(item + 1) }
                }
            }
            if attempt >= 3 || (hasStaleVisibleCell && attempt >= 2) {
                targetItems.formUnion(ips.map(\.item))
            }
            for item in targetItems {
                layout.invalidateHeight(at: item)
                (cv.cellForItem(at: IndexPath(item: item, section: 0)) as? SelfSizingCell)?.clearCachedHeight()
            }
            if attempt >= 2, let ds = dataSource {
                var snap = ds.snapshot()
                let ids = snap.itemIdentifiers
                let reconfigure = targetItems.sorted().compactMap {
                    $0 < ids.count ? ids[$0] : nil
                }
                if !reconfigure.isEmpty {
                    snap.reconfigureItems(reconfigure)
                    (cv as? NoAnimationCollectionView)?.isApplyingSnapshot = true
                    ds.apply(snap, animatingDifferences: false)
                    (cv as? NoAnimationCollectionView)?.isApplyingSnapshot = false
                }
            }
            if hasStaleVisibleCell && attempt >= 3 {
                let offset = cv.contentOffset
                cv.reloadData()
                cv.layoutIfNeeded()
                cv.setContentOffset(offset, animated: false)
            }
            // Reconfigure propagates on the next runloop turn; clear the
            // cell-side caches again there before re-measuring (same
            // ordering the attachment-size path uses), then recheck.
            DispatchQueue.main.async { [weak self] in
                guard let self, let cv = self.viewController?.collectionView,
                      let layout = self.viewController?.messageListLayout else { return }
                for item in targetItems {
                    (cv.cellForItem(at: IndexPath(item: item, section: 0)) as? SelfSizingCell)?.clearCachedHeight()
                }
                layout.invalidateLayout()
                cv.layoutIfNeeded()
            }
            layout.invalidateLayout()
            if frameAuditRechecks < 6 {
                frameAuditRechecks += 1
                scheduleVisibleFrameAudit(reason: "audit-recheck(\(reason))", delay: 0.7)
            }
        }

        /// [batch23-C] Largest (storage length − last measured length)
        /// among markdown views in `view`, 0 when every view's
        /// measurement describes its current storage.
        private static func hostedMarkdownUnmeasuredGrowth(in view: UIView) -> Int {
            var growth = 0
            if let tv = view as? SelectableMarkdownTextView,
               tv.window != nil, tv.lastSizedStorageLen >= 0 {
                growth = max(growth, tv.textStorage.length - tv.lastSizedStorageLen)
            }
            for sub in view.subviews {
                growth = max(growth, hostedMarkdownUnmeasuredGrowth(in: sub))
            }
            return growth
        }

        /// Coalesce rapid scroll signals into a single scroll action.
        /// Uses a short 80ms delay — just enough to batch multiple near-simultaneous
        /// signals without noticeable visual lag during streaming.
        func scheduleCoalescedScroll() {
            pendingScrollWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let isTracking = self.viewController?.collectionView?.isTracking ?? false
                if self.scrollMode != .autoScrolling || isTracking { return }
                self.scrollToBottomNow()
            }
            pendingScrollWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
        }
}
