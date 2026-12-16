import SwiftUI

/// The window shows one account at a time, the selected one; with several, the toolbar names it and switches.
struct MainWindowRoot: View {
    let accounts: AccountsModel
    let navigation: NavigationModel
    let pins: PinnedWorkflows
    let openSettings: () -> Void
    /// What Apple says of Xcode Cloud; nil (tests, previews) shows no notice.
    var appleStatus: AppleStatusStore?

    var body: some View {
        Group {
            if let session = accounts.selected {
                MainWindowView(
                    session: session, others: accounts.sessions.filter { $0.id != session.id }, navigation: navigation, pins: pins,
                    openSettings: openSettings, importUsageExport: { await accounts.importUsageExport(at: $0) }
                )
                // Sheets, tasks and what was typed belong to the account they were opened for.
                .id(session.id)
            } else {
                NotSetUpView(openSettings: openSettings)
            }
        }
        .environment(appleStatus)
        .toolbar {
            if accounts.hasSeveral {
                ToolbarItem(placement: .navigation) {
                    Picker("Account", selection: Binding(get: { accounts.selectedID }, set: { if let id = $0 { accounts.select(id) } })) {
                        ForEach(accounts.sessions) { session in
                            Text(session.name).tag(Optional(session.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .help("Switch to another App Store Connect account")
                }
            }
        }
    }
}

/// The three columns: sidebar, builds, detail. The columns are filled in by their own tickets; this is the frame.
struct MainWindowView: View {
    let session: AccountSession
    /// The other accounts: what they already hold decides whether the window may wait, and their first fetch shows in the sidebar.
    var others: [AccountSession] = []
    @Bindable var navigation: NavigationModel
    @Bindable var pins: PinnedWorkflows
    let openSettings: () -> Void
    let importUsageExport: (URL) async -> Void
    @State private var launchTarget: LaunchTarget?
    @State private var pauseTarget: WorkflowPauseTarget?
    @State private var editTarget: WorkflowEditTarget?
    /// The build whose TestFlight builds were last asked for in the app's sheet, answered or not.
    @State private var testFlightEndedRunID: String?
    /// The workflow whose details were last asked for, answered or not.
    @State private var workflowEndedID: String?
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var colorPanel = AppColorPanel()

    private var buildStore: BuildStore { session.buildStore }
    private var usageStore: UsageStore { session.usageStore }
    private var settings: SettingsModel { session.settings }
    private var extrasStore: BuildExtrasStore { session.extrasStore }
    private var workflowStore: WorkflowDetailStore { session.windowStores.workflowStore }
    private var artifactSaver: ArtifactSaver { session.windowStores.artifactSaver }
    private var launcher: BuildLauncher { session.windowStores.launcher }
    private var icons: AppIconStore { session.windowStores.icons }
    private var logOpener: LogOpener { session.windowStores.logOpener }
    private var workflowTests: WorkflowTestsModel { session.windowStores.workflowTests }
    private var pauser: WorkflowPauser { session.windowStores.pauser }
    private var palette: AppPalette { session.palette(for: buildStore.snapshot, summary: usageSummary) }
    private var failureCopier: BuildFailureCopier {
        BuildFailureCopier(buildStore: buildStore, extrasStore: extrasStore, logOpener: logOpener, excerpts: session.windowStores.logExcerpts)
    }

    var body: some View {
        switch contentState {
        case .ready:
            columns
        case .loading(let step):
            FirstFetchView(step: step)
        case .failed(let message, let isRetrying):
            FirstFetchFailedView(message: message, isRetrying: isRetrying, retry: { Task { await buildStore.refreshNow() } }, openSettings: openSettings)
        case .notSetUp:
            NotSetUpView(openSettings: openSettings)
        }
    }

    private var contentState: WindowContentState {
        .of(
            isConfigured: buildStore.isConfigured, hasAttemptedSync: buildStore.hasAttemptedSync, isSyncing: buildStore.isSyncing,
            hasContent: buildStore.snapshot.hasContent, anotherAccountHasContent: others.contains { $0.buildStore.snapshot.hasContent },
            errorMessage: buildStore.lastErrorMessage, step: buildStore.progress
        )
    }

    private var columns: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
                // Declared on the sidebar, the item sits in the part of the toolbar above it: it refreshes the whole account, not one column.
                .toolbar {
                    ToolbarSpacer(.flexible)
                    ToolbarItem {
                        RefreshButton(control: refreshControl, refresh: { Task { await buildStore.refreshNow() } })
                    }
                }
        } content: {
            Group {
                if navigation.sidebarSelection == .overview {
                    // The Overview is a page of its own: the list of builds steps aside until something else is picked.
                    Color.clear
                } else if navigation.sidebarSelection == .references, navigation.referenceScope == nil {
                    ReferencesListView(
                        buildStore: buildStore, store: session.windowStores.references, open: { navigation.referenceScope = $0 },
                        palette: palette, icons: icons
                    )
                } else {
                    BuildListView(
                        buildStore: buildStore, navigation: navigation,
                        scope: navigation.daySlice.map { BuildListScope.workflowDay($0.workflowID, $0.day) }
                            ?? navigation.referenceScope.map(BuildListScope.reference) ?? BuildListScope(navigation.sidebarSelection),
                        back: navigation.daySlice != nil ? { navigation.sidebarSelection = .overview }
                            : navigation.referenceScope == nil ? nil : { navigation.referenceScope = nil },
                        backTitle: navigation.daySlice != nil ? "Overview" : "Branches and pull requests",
                        older: session.windowStores.older, palette: palette, icons: icons,
                        failureCopier: failureCopier
                    )
                }
            }
            .navigationSplitViewColumnWidth(
                min: navigation.sidebarSelection == .overview ? 0 : 280, ideal: navigation.sidebarSelection == .overview ? 0 : 340,
                max: navigation.sidebarSelection == .overview ? 0 : 460
            )
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                SidebarToggleButton(visibility: $columnVisibility, hidden: .doubleColumn)
            }
            if let target = launchTargetForToolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { launchTarget = target } label: { LaunchButtonLabel() }
                        .buttonStyle(.glassProminent)
                        .help("Launch this workflow")
                }
            }
        }
        .sheet(item: $launchTarget) { target in
            LaunchSheet(
                target: target, launcher: launcher,
                onStarted: { run in
                    buildStore.insertStarted(run)
                    navigation.showBuild(run.id)
                },
                onNotAllowed: { settings.keyAccess = .readOnly }
            )
        }
        .sheet(item: $pauseTarget) { target in
            WorkflowPauseSheet(target: target, pauser: pauser, onNotAllowed: { settings.keyAccess = .readOnly })
        }
        .sheet(item: $editTarget) { target in
            WorkflowEditSheet(target: target, editor: session.windowStores.editor, onSaved: { _ in }, onNotAllowed: { settings.keyAccess = .readOnly })
        }
        .task(id: buildStore.snapshot.appIcons) { await icons.load(buildStore.snapshot.appIcons) }
        .task {
            // The detail views spend requests too: the budget shown follows what the client last saw.
            while !Task.isCancelled {
                await buildStore.updateRateLimit()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private var usageSummary: UsageSummary? {
        session.usageSummary(now: Date())
    }

    /// Busy while the account syncs, and while the window reads what it shows by itself.
    private var refreshControl: RefreshControl {
        let stores = session.windowStores
        let isLoading = stores.references.isLoading || !stores.older.loading.isEmpty
            || navigation.selectedBuildID.map(extrasStore.isLoading) == true
        return .current(isSyncing: buildStore.isSyncing, isLoading: isLoading, lastError: buildStore.lastError, budget: buildStore.rateLimit)
    }

    /// The scheduled workflows: the sync's entry, or the richer one read for the workflow's sheet.
    private var forecast: ScheduleForecast {
        let snapshot = buildStore.snapshot
        let summary = usageSummary
        return ScheduleForecast(
            workflows: snapshot.workflows.map { workflowStore.workflow(id: $0.id) ?? $0 }, products: snapshot.products,
            cycleEnd: summary?.cycle.end, usage: summary?.byWorkflow ?? [], now: Date()
        )
    }

    private var sidebar: some View {
        let summary = usageSummary
        return SidebarView(
            content: SidebarContent(snapshot: buildStore.snapshot, pinnedIDs: pins.ids, palette: session.palette(for: buildStore.snapshot, summary: summary)),
            pins: pins,
            selection: $navigation.sidebarSelection,
            cycle: CycleCard.Content(summary: summary),
            cycleIsPending: SkeletonRules.sidebarCycle(hasPlan: settings.plan != nil, isMeasuring: summary?.measurement.isMeasuring == true),
            setPlan: settings.plan == nil ? openSettings : nil,
            activity: session.activity(now: Date()),
            backgroundActivity: SyncActivity.background(among: others.map { ($0.name, $0.activity(now: Date())) }),
            budgetText: buildStore.rateLimit.map {
                String(localized: "\($0.remaining) req.", comment: "Foot of the sidebar: App Store Connect API requests left this hour. A few characters: the tooltip says it in full.")
            },
            budgetHelp: buildStore.rateLimit.map { String(localized: "\($0.remaining) of \($0.limit) requests left this hour") },
            artwork: icons.artwork(in: buildStore.snapshot, by: \.id),
            launch: canLaunch ? { row in
                guard let workflow = workflowStore.workflow(id: row.id) ?? buildStore.snapshot.workflow(id: row.id) else { return }
                launchTarget = makeLaunchTarget(for: workflow, productID: row.productID)
            } : nil,
            togglePause: canLaunch ? { workflow in askToTogglePause(workflowID: workflow.id) } : nil,
            chooseColor: { [session] product, choice in session.chooseColor(choice, forApp: product.paletteKey) },
            pickOtherColor: { [session, colorPanel] product in
                colorPanel.open(with: product.swatch.nsColor) { session.chooseColor(.custom($0), forApp: product.paletteKey) }
            }
        )
    }

    @ViewBuilder
    private var detail: some View {
        if let run = buildStore.snapshot.runs.first(where: { $0.id == navigation.selectedBuildID }) {
            BuildDetailView(
                run: run, buildStore: buildStore, extrasStore: extrasStore, artifactSaver: artifactSaver, onRebuild: rebuildAction(for: run),
                teamID: settings.issuerID.isEmpty ? nil : settings.issuerID,
                icons: icons, palette: palette,
                openBuild: { navigation.selectedBuildID = $0 }, logOpener: logOpener, ledger: usageStore.ledger, insights: session.failureInsights, logExcerpts: session.windowStores.logExcerpts, testHistory: workflowTests, testFlight: session.testFlight, distribution: distributionAccess, parts: navigation.buildParts
            )
            .environment(\.sourceOpening, sourceOpening(for: run))
        } else if navigation.sidebarSelection == .overview {
            OverviewScreen(
                session: session, palette: palette, summary: usageSummary, artwork: icons.artwork(in: buildStore.snapshot, by: \.id),
                actions: OverviewScreenActions(
                    openBuild: { navigation.showBuild($0) },
                    openWorkflow: { navigation.sidebarSelection = .workflow($0) },
                    openApp: { navigation.sidebarSelection = .product($0) },
                    openSettings: openSettings,
                    copyForAI: { id in
                        guard let run = buildStore.snapshot.runs.first(where: { $0.id == id }) else { return }
                        await failureCopier.copy(run)
                    },
                    showDay: { navigation.showDay(workflowID: $0, day: $1) }
                )
            ) {
                OverviewView(
                    summary: usageSummary, palette: palette, usage: usageStore,
                    openSettings: openSettings,
                    openUsagePage: { NSWorkspace.shared.open(AppStoreConnectLinks.xcodeCloudUsage(teamID: settings.issuerID)) },
                    importExport: importUsageExport,
                    displayNames: buildStore.snapshot.displayNames, artwork: icons.artwork(in: buildStore.snapshot, by: \.name),
                    breakdown: { row in
                        settings.plan.map {
                            WorkflowCostBreakdown(
                                product: row.productKey, workflow: row.workflow, snapshot: buildStore.snapshot, ledger: usageStore.ledger, plan: $0, now: Date()
                            )
                        }
                    },
                    forecast: forecast,
                    openWorkflow: { navigation.sidebarSelection = .workflow($0) }
                )
            }
        } else if case .workflow(let id) = navigation.sidebarSelection, let workflow = workflowStore.workflow(id: id) ?? buildStore.snapshot.workflow(id: id) {
            let product = buildStore.snapshot.products.first { $0.id == workflow.productID }
            WorkflowDetailView(
                model: WorkflowDetailModel(workflow: workflow, productName: product?.displayName), tests: workflowTests,
                isLoading: SkeletonRules.workflowSheet(isCached: workflowStore.workflow(id: id) != nil, loadEnded: workflowEndedID == id),
                openBuildTests: { id in
                    // The build stays in its workflow's list: only the sheet changes, on its tests.
                    navigation.buildParts.show(.tests, ofRun: id)
                    navigation.selectedBuildID = id
                },
                trends: WorkflowTrends(runs: buildStore.snapshot.runs.filter { $0.workflowID == id }),
                slowdown: WorkflowSlowdownModel.make(workflowID: id, snapshot: buildStore.snapshot, ledger: usageStore.ledger, summary: usageSummary, now: Date()),
                openBuild: { navigation.selectedBuildID = $0 },
                togglePause: canLaunch ? { askToTogglePause(workflowID: id) } : nil,
                xcodeWarning: XcodeVersionCheck.warning(
                    version: workflow.xcodeVersion ?? buildStore.snapshot.workflow(id: id)?.xcodeVersion, name: workflow.xcodeVersionName,
                    among: buildStore.snapshot.xcodeVersions
                ),
                editWorkflow: canLaunch && workflow.isLockedForEditing != true ? { editTarget = WorkflowEditTarget(workflow: workflow) } : nil,
                workflowURL: AppStoreConnectLinks.workflow(appID: product?.appID, workflowID: id, teamID: settings.issuerID.isEmpty ? nil : settings.issuerID)
            )
                .environment(\.sourceOpening, workflow.productID.map { sourceOpening(forProduct: $0) })
                .task(id: id) {
                    await loadWorkflow(id)
                    workflowEndedID = id
                }
        } else if case .product(let id) = navigation.sidebarSelection, let model = appOverview(productID: id) {
            AppOverviewView(
                model: model, swatch: palette.swatch(for: model.productKey), artwork: icons.artwork(in: buildStore.snapshot, by: \.id)[id], now: Date(),
                testFlight: testFlightText(for: model.testFlightRun),
                isTestFlightPending: SkeletonRules.testFlightPill(
                    hasShippedRun: model.testFlightRun != nil, hasText: testFlightText(for: model.testFlightRun) != nil,
                    loadEnded: model.testFlightRun.map { $0.id == testFlightEndedRunID } ?? false
                ),
                testFlightCard: testFlightCard(productID: id),
                testFlightLink: AppStoreConnectLinks.testFlight(appID: buildStore.snapshot.products.first { $0.id == id }?.appID, teamID: settings.issuerID.isEmpty ? nil : settings.issuerID),
                review: appReview(productID: id),
                chooseCountry: { chooseCountry($0, productID: id) },
                scrollTarget: navigation.appPage.request.flatMap { $0.productID == id ? DetailScrollTarget(id: $0.section.anchor, serial: $0.serial) : nil },
                didScroll: { navigation.appPage.finish($0) },
                openSettings: openSettings,
                openWorkflow: { navigation.sidebarSelection = .workflow($0) },
                openBuild: { navigation.selectedBuildID = $0 },
                openReference: { reference in
                    navigation.sidebarSelection = .references
                    navigation.referenceScope = reference
                }
            )
            // The conditions that start a workflow come with its own sheet's read: cache first, a request an hour at most.
            .task(id: id) { await workflowStore.load(productID: id) }
            // What the App Store reads kept on disk comes back for free; the reads themselves follow each sync's own pace.
            .task(id: id) { await loadAppStoreCaches(productID: id) }
            .task(id: model.testFlightRun?.id) { await loadTestFlightBuild(of: model.testFlightRun) }
        } else {
            ContentUnavailableView("Select a build", systemImage: "cloud")
        }
    }

    /// The app picked in the sidebar, from what the window already holds: no request.
    private func appOverview(productID: String) -> AppOverviewModel? {
        AppOverviewModel(
            productID: productID, snapshot: buildStore.snapshot, details: workflowStore.workflowsByID, summary: usageSummary,
            openPullRequests: session.windowStores.references.openPullRequests, now: Date()
        )
    }

    private func appReview(productID: String) -> AppPageReview {
        guard let product = buildStore.snapshot.products.first(where: { $0.id == productID }) else { return .none }
        return AppPageReview.make(product: product, session: session, teamID: settings.issuerID.isEmpty ? nil : settings.issuerID, now: Date())
    }

    private func loadAppStoreCaches(productID: String) async {
        guard let appID = buildStore.snapshot.products.first(where: { $0.id == productID })?.appID else { return }
        await session.testFlight.loadCache()
        await session.appStore.loadCache()
        await session.ratings.loadCache()
        await session.reviewTopics.loadCached(appID: appID)
    }

    /// A rating is per country: the choice is kept, and the new country is read once.
    private func chooseCountry(_ code: String, productID: String) {
        guard let appID = buildStore.snapshot.products.first(where: { $0.id == productID })?.appID else { return }
        session.ratings.setCountry(code, forAppID: appID)
        Task { await session.ratings.refresh(appID: appID) }
    }

    /// What the app's TestFlight card shows: its builds as the store read them, the first read as a skeleton, or why there is nothing to read.
    private func testFlightCard(productID: String) -> TestFlightCard.Content? {
        let store = session.testFlight
        if store.isForbidden { return .forbidden }
        if let reading = store.reading(for: productID), !reading.builds.isEmpty {
            return .rows(TestFlightCardModel.make(builds: reading.builds, usages: reading.usages ?? [:], feedback: reading.feedback ?? [], now: Date()))
        }
        return SkeletonRules.testFlightBuilds(hasBuilds: false, isReading: store.isReading(productID)) ? .loading : nil
    }

    /// The build an app last handed to TestFlight, as its own sheet read it; nil until it is known.
    private func testFlightText(for run: CIBuildRun?) -> String? {
        guard let run, let build = extrasStore.extras(for: run.id)?.betaBuilds?.first else { return nil }
        return AppOverviewText.testFlight(version: build.version, date: build.uploadedDate ?? run.finishedDate, now: Date())
    }

    /// What the disk holds comes back for free; Apple is only asked once per build, and not while the key's budget is nearly spent.
    private func loadTestFlightBuild(of run: CIBuildRun?) async {
        guard let run else { return }
        defer { testFlightEndedRunID = run.id }
        await extrasStore.loadCached(run)
        guard extrasStore.extras(for: run.id)?.betaBuilds == nil else { return }
        if let budget = buildStore.rateLimit, budget.remaining <= SyncSchedule.criticalRemaining { return }
        await extrasStore.loadBetaBuilds(for: run)
    }

    private var canLaunch: Bool {
        settings.keyAccess == .canLaunch
    }

    private var distributionAccess: TestFlightDistributionAccess {
        TestFlightDistributionAccess(
            groups: session.testFlightGroups, distributor: session.testFlightDistributor, testFlight: session.testFlight, canWrite: canLaunch,
            openSettings: openSettings, notAllowed: { [settings] in settings.keyAccess = .readOnly }
        )
    }

    /// Opens a build's files in Xcode from the app's local clone.
    private func sourceOpening(for run: CIBuildRun) -> SourceOpening {
        sourceOpening(forProduct: run.productID)
    }

    private func sourceOpening(forProduct productID: String) -> SourceOpening {
        let product = buildStore.snapshot.products.first { $0.id == productID }
        let opener = SourceOpener(repositories: session.localRepositories, product: product?.name ?? productID, appName: product?.displayName ?? productID)
        return SourceOpening { path, line in opener.open(path: path, line: line) }
    }

    /// The workflow of the build on screen, or the one picked in the sidebar.
    private var currentWorkflow: (workflow: CIWorkflow, productID: String, run: CIBuildRun?)? {
        let snapshot = buildStore.snapshot
        let run = snapshot.runs.first { $0.id == navigation.selectedBuildID }
        let workflowID: String? = run?.workflowID ?? { if case .workflow(let id) = navigation.sidebarSelection { id } else { nil } }()
        guard let workflowID else { return nil }
        let workflow = workflowStore.workflow(id: workflowID) ?? snapshot.workflow(id: workflowID)
        guard let workflow, let productID = workflow.productID ?? run?.productID ?? snapshot.runs.first(where: { $0.workflowID == workflowID })?.productID else { return nil }
        return (workflow, productID, run)
    }

    private var launchTargetForToolbar: LaunchTarget? {
        guard canLaunch, let current = currentWorkflow else { return nil }
        return makeLaunchTarget(for: current.workflow, productID: current.productID, preferredReference: current.run?.sourceBranchOrTag)
    }

    private func makeLaunchTarget(for workflow: CIWorkflow, productID: String, preferredReference: String? = nil) -> LaunchTarget {
        let recentRuns = buildStore.snapshot.runs.filter { $0.workflowID == workflow.id }
        return LaunchTarget(
            mode: .launch(workflow, preferredReference: preferredReference ?? recentRuns.first?.sourceBranchOrTag),
            productID: productID, recentRuns: recentRuns
        )
    }

    private func rebuildAction(for run: CIBuildRun) -> (() -> Void)? {
        guard canLaunch, run.executionProgress == .complete, let current = currentWorkflow else { return nil }
        return { launchTarget = LaunchTarget(mode: .rebuild(run, current.workflow), productID: current.productID) }
    }

    /// Opens the confirmation for the opposite of the workflow's state, as far as it is known.
    private func askToTogglePause(workflowID: String) {
        guard let workflow = workflowStore.workflow(id: workflowID) ?? buildStore.snapshot.workflow(id: workflowID),
              let isEnabled = workflow.isEnabled, workflow.isLockedForEditing != true
        else { return }
        pauseTarget = WorkflowPauseTarget(workflow: workflow, enable: !isEnabled)
    }

    private func loadWorkflow(_ id: String) async {
        let snapshot = buildStore.snapshot
        let productID = snapshot.workflow(id: id)?.productID ?? snapshot.runs.first { $0.workflowID == id }?.productID
        if let productID { await workflowStore.load(productID: productID) }
    }
}

/// No account, or one whose key is missing: the way to Settings.
private struct NotSetUpView: View {
    let openSettings: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Cumulus isn’t set up yet", systemImage: "key")
        } description: {
            Text("Add your App Store Connect API key to see your Xcode Cloud builds here.")
        } actions: {
            Button("Configure Cumulus…", action: openSettings)
                .buttonStyle(.borderedProminent)
        }
    }
}

/// The very first fetch of an account: nothing to show yet, so the window says what it is reading.
private struct FirstFetchView: View {
    let step: String?

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Fetching your Xcode Cloud builds")
            } icon: {
                ProgressView()
                    .controlSize(.large)
            }
        } description: {
            Text(step ?? String(localized: "Listing your apps and their builds…"))
        }
    }
}

/// The first fetch failed: the reason, and the two ways out.
private struct FirstFetchFailedView: View {
    let message: String
    let isRetrying: Bool
    let retry: () -> Void
    let openSettings: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn’t fetch your builds", systemImage: "exclamationmark.icloud")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
                .disabled(isRetrying)
            Button("Settings…", action: openSettings)
            if isRetrying {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }
}
