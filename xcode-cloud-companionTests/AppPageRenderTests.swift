import AppKit
import SwiftUI
import Testing
@testable import XcodeCloudCompanion

private struct QuietApp: ActivationPolicyControlling {
    func setActivationPolicy(_ policy: NSApplication.ActivationPolicy) -> Bool { true }
    func activate() {}
}

/// The real window over an account written to disk, with one app picked in the sidebar: its page as the app would draw it.
@MainActor
struct AppPageRig {
    let accounts: TestAccounts
    let session: AccountSession
    let navigation: NavigationModel
    let controller: MainWindowController
    let transport: MockTransport

    static let productID = "p1"

    /// Twelve builds of three workflows in the last three weeks, a plan, and the app's TestFlight builds on disk.
    static func snapshot(now: Date) -> BuildSnapshot {
        var release = CIWorkflow(id: "w-release", name: "Release", testDestinationCounts: [], productID: productID)
        release.actions = [CIWorkflowAction(name: "Archive – iOS", actionType: .archive, buildDistributionAudience: "APP_STORE_ELIGIBLE")]
        let tests = CIWorkflow(id: "w-tests", name: "Tests PR", testDestinationCounts: [], productID: productID)
        let nightly = CIWorkflow(id: "w-nightly", name: "Nightly", testDestinationCounts: [], productID: productID)
        let workflows = [release, tests, nightly]
        var runs: [CIBuildRun] = []
        var actions: [String: [CIBuildAction]] = [:]
        for index in 0..<12 {
            let workflow = workflows[index % 3]
            let created = now.addingTimeInterval(-Double(index) * 1.6 * 86_400 - 3_600)
            let minutes = 6.0 + Double(index % 4) * 3
            let failed = index == 2 || index == 7
            let run = CIBuildRun(
                id: "run-\(index)", productID: productID, number: 412 - index, createdDate: created, startedDate: created.addingTimeInterval(40),
                finishedDate: created.addingTimeInterval(40 + minutes * 60), executionProgress: .complete, completionStatus: failed ? .failed : .succeeded,
                startReason: "BRANCH_CHANGE", workflowID: workflow.id, workflowName: workflow.name, sourceBranchOrTag: index % 5 == 4 ? "release/1.4" : "main"
            )
            runs.append(run)
            let started = created.addingTimeInterval(40)
            actions[run.id] = [CIBuildAction(
                id: "a-\(index)", buildRunID: run.id, name: workflow.id == "w-release" ? "Archive – iOS" : "Build", actionType: workflow.id == "w-release" ? .archive : .build,
                startedDate: started, finishedDate: started.addingTimeInterval(minutes * 60), executionProgress: .complete,
                completionStatus: failed ? .failed : .succeeded, isRequiredToPass: true
            )]
        }
        return BuildSnapshot(
            products: [CIProduct(id: productID, name: "elan", productType: "APP", appID: "1", appName: "Elan", bundleID: nil)], runs: runs,
            actionsByRunID: actions, workflows: workflows
        )
    }

    static func testFlightFile(now: Date) -> TestFlightFile {
        func build(_ number: String, hoursAgo: Double) -> TestFlightBuild {
            TestFlightBuild(
                id: "id-\(number)", buildNumber: number, marketingVersion: "1.4", platform: "IOS", uploadedDate: now.addingTimeInterval(-hoursAgo * 3600),
                expirationDate: now.addingTimeInterval(80 * 86_400), isMarkedExpired: false, processing: .valid, internalState: .testing, externalState: .testing,
                review: .approved, reviewSubmittedDate: nil, groups: [TestFlightGroup(name: "Beta", isInternal: false)]
            )
        }
        func usage(_ installs: Int, _ sessions: Int, _ crashes: Int) -> TestFlightBuildUsage {
            TestFlightBuildUsage(installs: installs, sessions: sessions, crashes: crashes, feedbacks: 1, invites: nil, readAt: now)
        }
        let feedback = [
            TestFlightFeedback(
                id: "f1", kind: .screenshot, comment: "The evening reminder shows twice when I finish after midnight.", createdDate: now.addingTimeInterval(-86_400),
                deviceModel: "iPhone17_1", osVersion: "27.1", buildID: nil, buildNumber: "412"
            ),
        ]
        let reading = TestFlightReading(
            appID: "1", builds: [build("412", hoursAgo: 24), build("409", hoursAgo: 96)], readAt: now,
            usages: ["id-412": usage(41, 186, 2), "id-409": usage(27, 120, 4)], feedback: feedback, feedbackReadAt: now
        )
        return TestFlightFile(readings: [productID: reading])
    }

    static func make(
        ball: AppBallDemo.Mode? = nil, reviews: ReviewsBlockDemo.Mode? = nil, frameName: String? = nil, now: Date = Date()
    ) async throws -> AppPageRig {
        let accounts = TestAccounts()
        let session = try await accounts.add("Personal")
        session.appStore.demoMode = ball
        session.appStore.reviewsDemoMode = reviews
        session.settings.resetAnchor = now.addingTimeInterval(-12 * 86_400)
        try await BuildCacheStore(fileURL: session.paths.buildCache).save(snapshot(now: now))
        await TestFlightCache(fileURL: session.paths.testFlight).save(testFlightFile(now: now))
        session.reviewTopics.isOpen = { true }
        await accounts.model.loadCaches()
        let navigation = NavigationModel()
        navigation.sidebarSelection = .product(productID)
        let controller = MainWindowController(
            accounts: accounts.model, navigation: navigation, activation: ActivationPolicyCoordinator(app: QuietApp(), showsInDock: { true }),
            openSettings: {}, frameName: frameName
        )
        return AppPageRig(accounts: accounts, session: session, navigation: navigation, controller: controller, transport: accounts.transport)
    }

    func open(width: CGFloat, height: CGFloat, dark: Bool) async throws -> NSWindow {
        controller.show()
        let window = try #require(controller.window)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        resize(window, width: width, height: height)
        try await Task.sleep(for: .milliseconds(900))
        return window
    }

    /// `setContentSize` keeps a window inside the screen; a frame set outright does not, which a page longer than the screen needs.
    func resize(_ window: NSWindow, width: CGFloat, height: CGFloat) {
        let frame = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: width, height: height))
        window.setFrame(NSRect(x: 0, y: window.frame.maxY - frame.height, width: frame.width, height: frame.height), display: true)
    }

    /// The scroll view of the page: the tallest one in the window.
    static func pageScrollView(in window: NSWindow) -> NSScrollView? {
        func scrollViews(in view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] + view.subviews.flatMap(scrollViews) } ?? view.subviews.flatMap(scrollViews)
        }
        guard let content = window.contentView else { return nil }
        return scrollViews(in: content).filter { $0.documentView != nil }
            .max { ($0.documentView?.frame.height ?? 0) * $0.frame.width < ($1.documentView?.frame.height ?? 0) * $1.frame.width }
    }

    /// The page that scrolls in the detail column, whole: the window cannot be taller than the screen, so the page is scrolled
    /// one screen at a time and the pieces are laid end to end.
    static func pagePNG(of window: NSWindow) async throws -> Data? {
        guard let scroll = pageScrollView(in: window), let document = scroll.documentView else { return nil }
        let visible = scroll.contentView.bounds.height
        let total = document.frame.height
        let scale = window.backingScaleFactor
        let width = Int(scroll.bounds.width * scale)
        let height = Int(total * scale)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        var background = CGColor(gray: 1, alpha: 1)
        window.effectiveAppearance.performAsCurrentDrawingAppearance { background = NSColor.windowBackgroundColor.cgColor }
        context.setFillColor(background)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var offset: CGFloat = 0
        while offset < total {
            let y = min(offset, max(0, total - visible))
            scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? y : total - visible - y))
            scroll.reflectScrolledClipView(scroll.contentView)
            try await Task.sleep(for: .milliseconds(350))
            scroll.layoutSubtreeIfNeeded()
            scroll.displayIfNeeded()
            guard let rep = scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds) else { return nil }
            scroll.cacheDisplay(in: scroll.bounds, to: rep)
            if let image = rep.cgImage {
                context.draw(image, in: CGRect(x: 0, y: CGFloat(height) - (y + visible) * scale, width: CGFloat(width), height: visible * scale))
            }
            offset += visible
        }
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// The window as the user sees it, the part of the page below the fold included when the window is tall enough.
    static func png(of window: NSWindow) -> Data? {
        guard let view = window.contentView else { return nil }
        return SheetRig.png(of: view)
    }
}

/// The page of an app, in the real window: the blocks of the App Store above what the page always showed, and nothing that
/// crosses the width at which the page goes on two columns starts again.
@MainActor
@Suite(.serialized)
struct AppPageRenderTests {
    @Test func crossingTheTwoColumnWidthDrawsTheSamePageAsOpeningAtThatWidth() async throws {
        let rig = try await AppPageRig.make(ball: .busy, reviews: .topics)
        let window = try await rig.open(width: 1200, height: 1500, dark: false)
        defer { window.close() }

        rig.resize(window, width: 1700, height: 1500)
        try await Task.sleep(for: .milliseconds(900))
        rig.resize(window, width: 1200, height: 1500)
        try await Task.sleep(for: .milliseconds(900))
        rig.resize(window, width: 1700, height: 1500)
        try await Task.sleep(for: .milliseconds(900))
        window.makeKeyAndOrderFront(nil)
        let crossed = try #require(AppPageRig.png(of: window))

        let fresh = try await AppPageRig.make(ball: .busy, reviews: .topics)
        let freshWindow = try await fresh.open(width: 1700, height: 1500, dark: false)
        defer { freshWindow.close() }
        freshWindow.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(300))
        let expected = try #require(AppPageRig.png(of: freshWindow))
        if crossed != expected {
            Attachment.record(crossed, named: "crossed.png")
            Attachment.record(expected, named: "fresh.png")
        }
        #expect(crossed == expected, "the page after crossing the threshold differs from one opened at that width")
    }

    private final class Counter {
        var starts = 0
        var appearances = 0
    }

    /// The new blocks are full-width groups at the head of the page's `DetailScroll`, next to groups that change shape with the
    /// column count: a read started by one of them must not start again when the width crosses the threshold.
    @Test func aFullWidthBlockKeepsItsTasksWhenTheColumnsChange() async throws {
        let counter = Counter()
        let view = DetailScroll(spacing: 14, sideWidth: nil, equalHeights: true) { columns in
            Text("Header").detailPlacement(.full)
            Text("Block")
                .task { counter.starts += 1 }
                .onAppear { counter.appearances += 1 }
                .detailPlacement(.full)
            Text("Heading").detailPlacement(.full)
            Text("Cycle")
            if columns == .two {
                Text("Chart").detailPlacement(.side)
            }
            Text("Table").detailPlacement(.full)
            if columns == .two {
                Text("References")
                Text("Notes").detailPlacement(.side)
            } else {
                Text("Chart")
                Text("References")
            }
        }
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.orderBack(nil)
        defer { window.close() }
        for width in [700.0, 1100, 700, 1100, 800] as [CGFloat] {
            window.setContentSize(NSSize(width: width, height: 600))
            hosting.frame = NSRect(x: 0, y: 0, width: width, height: 600)
            try await Task.sleep(for: .milliseconds(250))
        }
        #expect(counter.starts == 1, "the block's task started \(counter.starts) times")
        #expect(counter.appearances == 1, "the block appeared \(counter.appearances) times")
    }
}
