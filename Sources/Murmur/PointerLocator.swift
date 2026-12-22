import AppKit
import SwiftUI

/// Finds the mouse pointer relative to the flock's center. It asks macOS
/// where the pointer is each frame rather than waiting for mouse events, so
/// it also works while another app is in front, and needs no permission.
@MainActor
final class PointerLocator {
    fileprivate weak var view: NSView?

    /// In world units on the screen plane, y up; nil with no window yet.
    var position: SIMD2<Float>? {
        guard let view, let window = view.window else { return nil }
        let center = window.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
        let mouse = NSEvent.mouseLocation
        let scale = ScreenSize.pointsPerUnit
        return SIMD2(Float((mouse.x - center.x) / scale), Float((mouse.y - center.y) / scale))
    }
}

/// An invisible view behind the flock that tells the locator where it is.
struct PointerAnchor: NSViewRepresentable {
    let locator: PointerLocator

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        locator.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { locator.view = view }
}
