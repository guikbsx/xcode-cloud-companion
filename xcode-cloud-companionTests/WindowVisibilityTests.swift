import AppKit
import Testing
@testable import XcodeCloudCompanion

@MainActor
struct WindowVisibilityTests {
    private final class Window: NSWindow {
        var simulatedVisibility = false
        override var occlusionState: NSWindow.OcclusionState { simulatedVisibility ? .visible : [] }

        func setVisibleForTest(_ value: Bool) {
            simulatedVisibility = value
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
        }
    }

    @Test func motionFollowsOnlyTheHostingWindow() {
        let window = Window()
        let other = Window()
        let visibility = WindowVisibility()
        let view = WindowVisibilityView()
        view.visibility = visibility
        window.contentView = view
        #expect(!visibility.isVisible)
        other.setVisibleForTest(true)
        #expect(!visibility.isVisible)
        window.setVisibleForTest(true)
        #expect(visibility.isVisible)
        window.setVisibleForTest(false)
        #expect(!visibility.isVisible)
        window.setVisibleForTest(true)
        #expect(visibility.isVisible)
        window.contentView = nil
        #expect(!visibility.isVisible)
        other.contentView = view
        #expect(visibility.isVisible)
    }
}
