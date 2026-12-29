import SwiftUI

@Observable
final class WindowVisibility {
    fileprivate(set) var isVisible = false
}

extension View {
    func trackingWindowVisibility() -> some View {
        modifier(VisibilityTracking())
    }
}

private struct VisibilityTracking: ViewModifier {
    @State private var visibility = WindowVisibility()

    func body(content: Content) -> some View {
        content.environment(visibility)
            .background { WindowProbe(visibility: visibility).frame(width: 0, height: 0) }
    }
}

private struct WindowProbe: NSViewRepresentable {
    let visibility: WindowVisibility

    func makeNSView(context: Context) -> WindowVisibilityView {
        let view = WindowVisibilityView()
        view.visibility = visibility
        return view
    }

    func updateNSView(_ nsView: WindowVisibilityView, context: Context) {}
}

// A menu item may move between windows, and a closed window can keep its SwiftUI hierarchy.
final class WindowVisibilityView: NSView {
    var visibility: WindowVisibility?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        let name = NSWindow.didChangeOcclusionStateNotification
        center.removeObserver(self, name: name, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(updateVisibility(_:)), name: name, object: window)
        }
        updateVisibility(nil)
    }

    @objc private func updateVisibility(_ notification: Notification?) {
        visibility?.isVisible = window?.occlusionState.contains(.visible) == true
    }
}
