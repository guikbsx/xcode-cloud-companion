import Foundation
import Observation

enum SidebarSelection: Hashable {
    case overview
    case allBuilds
    /// The view by branch and pull request.
    case references
    case product(String)
    case workflow(String)
}

/// One day of one workflow: what the Overview's “See the day” lists.
nonisolated struct WorkflowDay: Hashable, Sendable {
    let workflowID: String
    /// The start of the day.
    let day: Date
}

/// Where the main window is looking; the menu and the URL scheme drive it as well as the clicks.
@Observable
final class NavigationModel {
    /// Picking something else in the sidebar clears the build, so the right column shows what was picked.
    var sidebarSelection: SidebarSelection = .allBuilds {
        didSet {
            if oldValue != sidebarSelection {
                selectedBuildID = nil
                referenceScope = nil
                daySlice = nil
            }
        }
    }
    var selectedBuildID: String?
    /// Under “Branches and pull requests”, the reference whose builds the middle column lists; nil shows the references.
    var referenceScope: AppReference? {
        didSet {
            if oldValue != referenceScope { selectedBuildID = nil }
        }
    }
    /// Under “All builds”, the day of a workflow that the Overview asked to see: the middle column lists those builds alone.
    var daySlice: WorkflowDay? {
        didSet {
            if oldValue != daySlice { selectedBuildID = nil }
        }
    }
    /// Which parts of the build sheets are open, and the part another screen asked to see.
    let buildParts = BuildPartsState()
    /// The block of an app's page that an address or a banner asked to see.
    let appPage = AppPageState()

    /// Every build is in "All builds", whatever app or workflow was picked before.
    func showBuild(_ id: String, part: BuildPart? = nil) {
        sidebarSelection = .allBuilds
        daySlice = nil
        selectedBuildID = id
        if let part {
            buildParts.show(part, ofRun: id)
        }
    }

    /// The builds a workflow ran on one day, in the list of builds, with none of them open.
    func showDay(workflowID: String, day: Date) {
        sidebarSelection = .allBuilds
        selectedBuildID = nil
        daySlice = WorkflowDay(workflowID: workflowID, day: day)
    }

    /// Another account is on screen: an app, a workflow or a build of the one before means nothing in it.
    func accountDidChange() {
        switch sidebarSelection {
        case .product, .workflow: sidebarSelection = .allBuilds
        case .overview, .allBuilds:
            selectedBuildID = nil
            daySlice = nil
        case .references:
            selectedBuildID = nil
            referenceScope = nil
        }
    }

    /// Opens what a `cumulus://` address names; anything else is ignored.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard let destination = CumulusURL.destination(of: url) else { return false }
        switch destination {
        case .build(let id): showBuild(id)
        case .overview: sidebarSelection = .overview
        case .references: sidebarSelection = .references
        case .builds:
            sidebarSelection = .allBuilds
            selectedBuildID = nil
            daySlice = nil
        case .app(let productID): sidebarSelection = .product(productID)
        case .appSection(let productID, let section):
            sidebarSelection = .product(productID)
            appPage.show(section, ofProduct: productID)
        }
        return true
    }
}

/// A block of an app's page that an address can bring into view: `#review` (who has the ball) or `#reviews` (what people say).
nonisolated enum AppPageSection: String, Equatable, Sendable {
    case review, reviews

    /// The identifier of the block in the page's scrolling content.
    var anchor: String {
        switch self {
        case .review: "appball.block"
        case .reviews: ReviewsBlockModel.blockID
        }
    }
}

/// The block of an app's page that another screen asked to see, scrolled to once the page is on screen.
@Observable
final class AppPageState {
    struct Request: Equatable {
        let productID: String
        let section: AppPageSection
        let serial: Int
    }

    private(set) var request: Request?
    private var serial = 0

    func show(_ section: AppPageSection, ofProduct productID: String) {
        serial += 1
        request = Request(productID: productID, section: section, serial: serial)
    }

    /// The page has scrolled to the request: it is not asked again.
    func finish(_ finished: DetailScrollTarget) {
        if let request, request.serial == finished.serial { self.request = nil }
    }
}

/// `cumulus://build/<buildRunID>`, `cumulus://overview`, which may name its account (`?account=<id>`),
/// `cumulus://references`, `cumulus://builds` (the list of all builds) and `cumulus://app/<productID>` (one app's overview, which
/// may end in `#review` or `#reviews` to bring that block into view): read-only, no address ever launches or changes anything.
nonisolated enum CumulusURL {
    static let scheme = "cumulus"

    enum Destination: Equatable {
        /// A build names itself alone: the app finds the account that holds it.
        case build(String)
        case overview(accountID: String?)
        /// The view by branch and pull request of the account on screen.
        case references
        /// The list of all builds, with no build open.
        case builds
        /// One app's overview, by its Xcode Cloud product; the app finds the account that holds it.
        case app(String)
        /// One app's overview, scrolled to a block.
        case appSection(String, AppPageSection)
    }

    static let overview = URL(string: "\(scheme)://overview")
    static let references = URL(string: "\(scheme)://references")
    static let builds = URL(string: "\(scheme)://builds")

    static func overview(accountID: String?) -> URL? {
        guard let accountID, Account.isValid(id: accountID) else { return overview }
        return URL(string: "\(scheme)://overview?account=\(accountID)")
    }

    static func build(id: String) -> URL? {
        guard isValid(id: id) else { return nil }
        return URL(string: "\(scheme)://build/\(id)")
    }

    static func app(productID: String, section: AppPageSection? = nil) -> URL? {
        guard isValid(id: productID) else { return nil }
        return URL(string: "\(scheme)://app/\(productID)" + (section.map { "#\($0.rawValue)" } ?? ""))
    }

    static func destination(of url: URL) -> Destination? {
        guard url.scheme == scheme else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.host() == "overview" {
            guard parts.isEmpty else { return nil }
            let account = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "account" }?.value
            return .overview(accountID: account.flatMap { Account.isValid(id: $0) ? $0 : nil })
        }
        if url.host() == "references" {
            return parts.isEmpty ? .references : nil
        }
        if url.host() == "builds" {
            return parts.isEmpty ? .builds : nil
        }
        if url.host() == "app" {
            guard parts.count == 1, isValid(id: parts[0]) else { return nil }
            guard let fragment = url.fragment(), !fragment.isEmpty else { return .app(parts[0]) }
            return AppPageSection(rawValue: fragment).map { .appSection(parts[0], $0) } ?? .app(parts[0])
        }
        guard url.host() == "build" else { return nil }
        guard parts.count == 1, isValid(id: parts[0]) else { return nil }
        return .build(parts[0])
    }

    /// Build run identifiers are UUIDs: nothing else is accepted.
    private static func isValid(id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
}
