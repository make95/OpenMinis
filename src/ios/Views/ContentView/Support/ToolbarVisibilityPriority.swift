//
//  ToolbarVisibilityPriority.swift
//  Minis
//
//  [UI-261024-01] Toolbar item priorities, applied where the OS has them.
//
//  iOS 15.4 port: ToolbarItemVisibilityPriority / ToolbarContent.visibilityPriority
//  are iOS 27 APIs absent from this SDK, so the priority is a no-op here. The
//  MinisToolbarPriority cases and minisVisibilityPriority(...) entry point are
//  preserved so call sites compile unchanged.
//

import SwiftUI

/// [UI-261024-01] Which toolbar items stay visible when the bar runs out of
/// room. iOS 27 and later only; earlier systems keep their usual behaviour.
enum MinisToolbarPriority {
    case low, standard, high
    /// Above every other item: the last to leave the bar.
    case highest
}

extension ToolbarContent {
    /// See `MinisToolbarPriority`. No-op on iOS 15 (the priority types are
    /// iOS 27 and unavailable in this SDK).
    @ToolbarContentBuilder
    func minisVisibilityPriority(_ priority: MinisToolbarPriority) -> some ToolbarContent {
        self
    }
}