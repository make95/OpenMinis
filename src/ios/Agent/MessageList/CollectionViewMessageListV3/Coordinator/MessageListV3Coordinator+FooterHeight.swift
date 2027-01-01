//
//  MessageListV3Coordinator+FooterHeight.swift
//  Minis - V3 chat message list (Agent/MessageList/CollectionViewMessageListV3)
//
//  Targeted invalidation of footer height caches for visible footers.
//
//  Seam: one `extension CollectionViewMessageListV3.Coordinator`. Members keep
//  the 8-space indent of the class body they came from, so text searches and
//  the source-pinning tests in MinisTests/Standalone still match. Stored state
//  is declared in MessageListV3Coordinator.swift (search "Stored state of
//  +FooterHeight" there, or the prelude at the top of the class).
//
//  File map and split rules: CollectionViewMessageListV3.swift (this folder).
//

import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

extension CollectionViewMessageListV3.Coordinator {

        // MARK: - Footer spacing policy

        /// [T-ios-footer-hug] Whether a footer shows prominent content (error
        /// banner, resume banner, typing indicator) and so keeps the full
        /// itemSpacing above it, instead of hugging the block above like the
        /// quiet meta/usage row. Mirrors BridgedAssistantFooterV3's sections.
        ///
        /// [T-interrupt-banner-gap] One function for both callers: the snapshot
        /// seed loop and `updateBridge` (via `refreshFooterHug`).
        func isFooterProminent(_ footerMsgId: UUID, footerMessage footerMsg: ChatMessage?,
                               messages: [ChatMessage], vm: AIChatViewModel) -> Bool {
            let isLastMsg = messages.last?.id == footerMsgId
            let hasError = footerMsg?.error != nil
            let showsResume = isLastMsg && !hasError
                && vm.canResume && !vm.isProcessing
            // [T-ios-first-block-footer-gap] `isActive` must mirror
            // the VIEW's typing-indicator condition VERBATIM, which
            // is `bridge.isActiveMessage && !hasVisibleContent`.
            // The `hasVisibleContent` half was missing here, so this
            // seed said "prominent" (48pt) for the whole turn while
            // `BridgedAssistantFooterV3` had already stopped drawing
            // the indicator the moment the first block appeared.
            //
            // That mismatch is why invalidating the footer was not
            // enough: the log shows `[footer-collapse] … invalidated`
            // immediately followed by `[footer] seeded=48
            // prominent=true` in the SAME pass — the seed re-applied
            // the stale 48pt a few lines later, so the frame never
            // actually shrank and `stale-height held=48 needs=22`
            // kept firing.
            //
            // [T-ios-typing-indicator-scope] Same single source of
            // truth the view uses, so the seeded height and the
            // rendered row can never disagree.
            //
            // [T-queued-candidate-spacing] "Active" is the live
            // tail, like the bridge: with a queued candidate
            // below, `isLastMsg` is false for the reply in
            // progress, so its "is thinking…" row was seeded as a
            // quiet footer and glued to the tool row above it.
            let isLiveTail = Self.liveTailMessage(in: messages)?.id == footerMsgId
            let isActive = isLiveTail && vm.isProcessing
                && (footerMsg?.shouldShowTypingIndicator ?? false)
            return hasError || showsResume || isActive
        }

        /// [T-interrupt-banner-gap] Re-apply the hug policy for one footer
        /// outside a snapshot apply.
        ///
        /// The policy used to be written only by the snapshot seed loop. Stop
        /// sets `canResume` AFTER the last apply of the turn (which, with the
        /// item list unchanged, is skipped anyway), so the resume banner kept
        /// the "quiet footer" policy and sat glued to the row above (~2pt gap
        /// instead of the 8pt itemSpacing) until the session was reopened and
        /// a fresh apply re-evaluated it.
        func refreshFooterHug(messageId: UUID, message: ChatMessage, in messages: [ChatMessage]) {
            guard let vm,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource,
                  let idx = ds.snapshot().itemIdentifiers.firstIndex(of: .assistantFooter(messageId))
            else { return }
            let prominent = isFooterProminent(messageId, footerMessage: message, messages: messages, vm: vm)
            guard layout.setFooterHug(!prominent, at: idx) else { return }
            layout.invalidateLayout()
            AppLogger(category: "BottomGapDiag").info(
                "[BottomGapDiag][footer-hug] msg=\(messageId.uuidString.prefix(8)) idx=\(idx) "
                + "prominent=\(prominent) — spacing policy refreshed outside a snapshot apply")
        }

        // MARK: - Footer height invalidation

        /// [T-ios-plaf-cache-footer-staleness] Drop the cached height of every
        /// VISIBLE assistant-footer cell, both cell-side and layout-side.
        ///
        /// Needed because the footer's height is driven by `@Published` state on
        /// `CellStateBridgeV2` (`showUsage`, `isActiveMessage`, `canResume`,
        /// the auto-retry fields) rather than by the message content that forms
        /// the diffable item identity. Those flips re-render the SwiftUI body
        /// in place without changing the snapshot, so nothing on the normal
        /// invalidation path (applyContentConfiguration / prepareForReuse) ever
        /// runs and `SelfSizingCell`'s now-unbounded height cache goes stale.
        ///
        /// Deliberately scoped to `visibleCells`: an off-screen footer will be
        /// configured from scratch when it scrolls back in (cell provider →
        /// applyContentConfiguration), so it needs nothing here.
        ///
        /// `messageId == nil` invalidates every visible footer; passing an id
        /// narrows it to that message's footer.
        /// [PERF-261103-01] The same for a set of messages, in one pass over
        /// the snapshot. Empty set: nothing.
        func invalidateFooterHeightCaches(messageIds: Set<UUID>) {
            guard !messageIds.isEmpty,
                  let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource else { return }
            for (i, item) in ds.snapshot().itemIdentifiers.enumerated() {
                guard case .assistantFooter(let mid) = item, messageIds.contains(mid) else { continue }
                (cv.cellForItem(at: IndexPath(item: i, section: 0)) as? SelfSizingCell)?.clearCachedHeight()
                invalidateFooterLayoutHeight(at: i, messageId: mid, layout: layout)
            }
        }

        /// [T-interrupt-banner-hit] Seed height for a footer that has not
        /// measured yet (or whose measured height was just invalidated).
        ///
        /// [batch21-A] The seed is now the SUM of the sections the footer
        /// actually stacks (BridgedAssistantFooterV3: VStack spacing 8,
        /// vertical padding 2+2), not one flat prominent tier:
        ///   typing row 20 (15pt medium line) · banner 52 (44pt button hit
        ///   area + 4+4 banner padding) · usage row 18 (10pt capsule + 3+3)
        /// so a lone banner seeds 56 — batch15's 52 forgot the footer's own
        /// 4pt padding and under-seeded every banner by exactly that — and
        /// typing-over-error (auto-retry: the indicator and the red banner
        /// are on screen together) seeds 84 instead of cropping to 52.
        /// The quiet footer keeps the old 4pt.
        static func footerSeedHeight(typing: Bool, banner: Bool, usage: Bool) -> CGFloat {
            var sections: [CGFloat] = []
            if typing { sections.append(20) }
            if banner { sections.append(52) }
            if usage { sections.append(18) }
            guard !sections.isEmpty else { return 4 }
            return sections.reduce(0, +) + CGFloat(sections.count - 1) * 8 + 4
        }

        /// The seed for one message's footer in its CURRENT state, for the
        /// invalidation paths that run outside a snapshot apply (where the
        /// seed loop never re-runs). Falls back to the lone-banner tier
        /// when the message is no longer around: the row is about to leave
        /// the snapshot anyway, and over-seeding beats the 200pt default.
        ///
        /// Section visibility mirrors BridgedAssistantFooterV3's branches.
        /// The bridge is preferred where it exists (it carries the
        /// tracker-active gate on canResume and the live-tail rule on
        /// isActiveMessage, both already applied by updateBridge); the vm
        /// derivation covers a footer whose bridge has not been created yet
        /// (snapshot seed loop on first display).
        func footerSeedHeight(messageId: UUID, messages: [ChatMessage]? = nil) -> CGFloat {
            let msgs = messages ?? vm?.messages ?? []
            guard let vm, let message = msgs.first(where: { $0.id == messageId })
            else { return Self.footerSeedHeight(typing: false, banner: true, usage: false) }
            let bridge = cellBridges[messageId]
            let isLast = msgs.last?.id == messageId
            let typing = (bridge?.isActiveMessage ?? (isLast && vm.isProcessing))
                && message.shouldShowTypingIndicator
            let banner = message.error != nil
                || (bridge?.canResume ?? (isLast && vm.canResume && !vm.isProcessing))
            return Self.footerSeedHeight(typing: typing, banner: banner,
                                         usage: bridge?.showUsage ?? false)
        }

        /// [T-interrupt-banner-hit] Drop a footer's layout-side height AND
        /// the fallbacks `prepare()` would otherwise resurrect: the precalc
        /// (a real measured height of the OLD shape) and the estimate (the
        /// old shape's seed, e.g. 4pt quiet under a fresh resume banner).
        /// `invalidateHeight` alone removes only the measured cache, so the
        /// frame stayed at the stale fallback until something re-measured —
        /// which, with the hug unchanged, nothing did.
        ///
        /// [batch21-A] Why batch15's estimate rewrite did not hold on
        /// iOS 15: the deferred reconfigure it scheduled runs
        /// `configureCell`, whose tail re-estimates every unmeasured,
        /// un-precalc'd row through the STATIC `estimateItemHeight` — and
        /// that function cannot see the bridge, so a resume/typing footer
        /// (no `message.error`) estimated back to the quiet 4pt, silently
        /// overwriting the 52pt seed. `prepare()` then framed the banner
        /// cell at 4pt, and nothing corrected it: on iOS 15 the legacy
        /// hosting view's `invalidateIntrinsicContentSize` does not make
        /// UIKit re-ask `preferredLayoutAttributesFitting` for an
        /// already-visible cell (that invalidation plumbing is
        /// UIHostingConfiguration's, iOS 16+), so the correction batch15
        /// was waiting for never arrived. The banner rendered centred on
        /// a 4pt frame, cropped by `contentView.clipsToBounds`, its
        /// button outside the cell — misaligned and untappable.
        ///
        /// So the seed is written as the MEASURED height, not only the
        /// estimate: `prepare()` prefers it over every fallback,
        /// `configureCell`'s re-estimate tail is gated on
        /// `cachedHeight == nil` and cannot clobber it, and the frame is
        /// right on the next layout pass whether or not UIKit ever
        /// re-measures. A real self-size that disagrees by >2pt still
        /// wins through the normal invalidation context. The explicit
        /// `invalidateLayout()` is the other half batch15 lacked: with
        /// the hug unchanged, nothing else asked `prepare()` to re-flow.
        func invalidateFooterLayoutHeight(at index: Int, messageId: UUID, layout: MessageListLayout) {
            layout.invalidateHeight(at: index)
            layout.clearPrecalcHeight(at: index)
            let seed = footerSeedHeight(messageId: messageId)
            layout.setEstimatedHeight(seed, at: index)
            layout.setMeasuredHeight(seed, at: index)
            layout.invalidateLayout()
        }

        /// [T-interrupt-banner-hit] Force the footer cell to re-measure on
        /// the next runloop turn, mirroring the typing-disappears path in
        /// +Snapshot: clear the caches again (by then the cell is realised,
        /// so the cell-side cache can go too), then `reconfigureItems` +
        /// `apply` so UIKit asks SwiftUI for a new size instead of keeping
        /// the frame it already has.
        ///
        /// Deferred because `updateBridge` can run inside a snapshot apply
        /// or cell configuration, where a nested apply is a re-entrancy
        /// hazard. De-duplicated per (coordinator, message): several shape
        /// flips within one runloop turn need only the one reconfigure,
        /// which reads the latest bridge state when it runs. The pending
        /// mark is cleared before the apply, so a genuine flip caused by
        /// the apply itself can schedule a fresh pass — while a same-shape
        /// `updateBridge` from the apply schedules nothing, so this cannot
        /// loop.
        func scheduleFooterReconfigure(messageId: UUID) {
            let key = FooterReconfigureKey(owner: ObjectIdentifier(self), messageId: messageId)
            guard FooterReconfigurePending.keys.insert(key).inserted else { return }
            DispatchQueue.main.async { [weak self] in
                FooterReconfigurePending.keys.remove(key)
                guard let self, let ds = self.dataSource else { return }
                self.invalidateFooterHeightCaches(messageId: messageId)
                var snap = ds.snapshot()
                let footerItem = MessageListItem.assistantFooter(messageId)
                guard snap.itemIdentifiers.contains(footerItem) else { return }
                snap.reconfigureItems([footerItem])
                ds.apply(snap, animatingDifferences: false)
                AppLogger(category: "BottomGapDiag").info(
                    "[BottomGapDiag][footer-reconfig] msg=\(messageId.uuidString.prefix(8)) "
                    + "— shape flip, caches cleared + cell reconfigured, footer must re-measure now")
            }
        }

        func invalidateFooterHeightCaches(messageId: UUID? = nil) {
            guard let cv = viewController?.collectionView,
                  let layout = viewController?.messageListLayout,
                  let ds = dataSource else { return }
            let items = ds.snapshot().itemIdentifiers
            for (i, item) in items.enumerated() {
                guard case .assistantFooter(let mid) = item else { continue }
                if let messageId, mid != messageId { continue }
                let ip = IndexPath(item: i, section: 0)
                let cellForFooter = cv.cellForItem(at: ip) as? SelfSizingCell

                // [T-ios-footer-extra-gap] DEFENSIVE, not a root-cause fix.
                //
                // `invalidateHeight` needs no cell, so it should not sit behind
                // the cell lookup — the old `guard let cell … else { continue }`
                // skipped the layout-side invalidate whenever the footer was not
                // currently realised. Field logs (2026-08-10 09:30:06, idx=179)
                // confirm that branch does fire, though in that instance nothing
                // was cached and the skip was harmless.
                //
                // Kept separate deliberately: the cell clear still requires a
                // cell, the layout invalidate no longer does. This closes the
                // asymmetry without claiming it explains the reported gap.
                cellForFooter?.clearCachedHeight()
                // [T-interrupt-banner-hit] Also drop the precalc and rewrite
                // the estimate to the new shape's seed — see
                // `invalidateFooterLayoutHeight`.
                invalidateFooterLayoutHeight(at: i, messageId: mid, layout: layout)
            }
        }
}

/// [T-interrupt-banner-hit] De-duplication for `scheduleFooterReconfigure`.
/// File-scope because the coordinator's stored state lives in
/// MessageListV3Coordinator.swift, which this change deliberately does not
/// touch; keyed by coordinator identity so two lists showing the same
/// message (main chat + a sheet) never suppress each other's reconfigure.
/// Main-thread only: `updateBridge` and the deferred block both run there.
private struct FooterReconfigureKey: Hashable {
    let owner: ObjectIdentifier
    let messageId: UUID
}

private enum FooterReconfigurePending {
    static var keys: Set<FooterReconfigureKey> = []
}
