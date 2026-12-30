//
//  VerticalBarProbe.swift
//  Minis
//
//  [UI-261025-03] Whether the system puts this window's bars in its vertical
//  bar (iPhone Duo), for SwiftUI views.
//
//  iOS 15.4 port: vertical-bar detection relies on iOS 27.1 trait APIs
//  (UITraitCollection.verticalBarEdge / systemTraitsAffectingVerticalBarEdge)
//  that are absent from this SDK, and iPhone Duo does not exist on iOS 15.
//  The probe is therefore a no-op that always reports false; the public
//  surface (binding + sceneUsesVerticalBar) is preserved so call sites are
//  unchanged.
//

import SwiftUI
import UIKit

struct VerticalBarProbe: UIViewRepresentable {
    @Binding var usesVerticalBar: Bool

    final class ProbeView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isHidden = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    }

    /// Always false on iOS 15 (no vertical bar exists before iOS 27.1).
    @MainActor
    static func sceneUsesVerticalBar() -> Bool { false }

    func makeUIView(context: Context) -> ProbeView {
        ProbeView(frame: .zero)
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {}
}