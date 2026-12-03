import Foundation

/// What was said of each version of an app, by version: a banner speaks once for each step of a trip through the review.
nonisolated struct AppStoreAlertState: Codable, Sendable, Equatable {
    /// The steps (`AppStoreReviewPhase` raw values, and `phasedComplete`) said or already reached when the app was first read.
    var reported: [String: Set<String>] = [:]
}

nonisolated struct AppStoreAlerts: Sendable, Equatable {
    var inReview: [LocalNotification] = []
    var approved: [LocalNotification] = []
    var rejected: [LocalNotification] = []
    /// A version that went live, and a phased release that reached everyone.
    var live: [LocalNotification] = []
    var state = AppStoreAlertState()
}

/// Turns two reads of an app's App Store versions into banners: a version in review, approved, refused, live, and a phased
/// release that is over. A step is only said when the read before showed the version in another one, so a refusal that Apple no
/// longer shows in its history is never announced late.
nonisolated enum AppStoreAlertPlanner {
    static let phasedComplete = "phasedComplete"

    /// `isBaseline` is the first read of the app in this session: it says where things stand, and what is already reached is not news.
    static func evaluate(
        app: AppStoreApp, previous: AppStoreAppReading?, reading: AppStoreAppReading, state: AppStoreAlertState, isBaseline: Bool,
        locale: Locale = .autoupdatingCurrent
    ) -> AppStoreAlerts {
        var alerts = AppStoreAlerts()
        let ids = Set(reading.versions.map(\.id))
        var next = AppStoreAlertState(reported: state.reported.filter { ids.contains($0.key) })
        let baseline = isBaseline || previous == nil

        for version in reading.versions {
            let phase = AppStoreReviewPhase.of(version, submissions: reading.submissions)
            var said = next.reported[version.id] ?? []
            defer { next.reported[version.id] = said.isEmpty ? nil : said }

            if baseline {
                if let phase { said.insert(phase.rawValue) }
                if version.phasedRelease?.state == .complete { said.insert(phasedComplete) }
                continue
            }
            guard let previous, let before = previous.version(id: version.id) else { continue }
            let phaseBefore = AppStoreReviewPhase.of(before, submissions: previous.submissions)

            if let phase, phase != phaseBefore {
                if phase == .waiting {
                    said = []
                } else if !said.contains(phase.rawValue) {
                    said.insert(phase.rawValue)
                    let banner = notification(phase, of: version, in: app, locale: locale)
                    switch phase {
                    case .inReview: alerts.inReview.append(banner)
                    case .approved: alerts.approved.append(banner)
                    case .rejected: alerts.rejected.append(banner)
                    case .live: alerts.live.append(banner)
                    case .waiting: break
                    }
                }
            }
            if version.phasedRelease?.state == .complete, before.phasedRelease?.state != .complete, !said.contains(phasedComplete) {
                said.insert(phasedComplete)
                alerts.live.append(LocalNotification(
                    id: "appstore-\(phasedComplete)-\(version.id)", title: AppStoreAlertText.phasedCompleteTitle(version: version.versionString),
                    body: "", url: CumulusURL.app(productID: app.productID, section: .review), thread: app.productID
                ))
            }
        }
        alerts.state = next
        return alerts
    }

    private static func notification(_ phase: AppStoreReviewPhase, of version: AppStoreVersion, in app: AppStoreApp, locale: Locale) -> LocalNotification {
        let label = version.versionString
        let title: String
        var body = ""
        switch phase {
        case .inReview:
            title = AppStoreAlertText.inReviewTitle(app: app.name, version: label)
        case .approved:
            title = AppStoreAlertText.approvedTitle(app: app.name, version: label)
            body = AppStoreAlertText.approvedBody(version, locale: locale)
        case .rejected:
            title = AppStoreAlertText.rejectedTitle(app: app.name, version: label)
            body = AppStoreAlertText.rejectedBody()
        case .live, .waiting:
            title = AppStoreAlertText.liveTitle(app: app.name, version: label)
        }
        return LocalNotification(
            id: "appstore-\(phase.rawValue)-\(version.id)", title: title, body: body,
            url: CumulusURL.app(productID: app.productID, section: .review), thread: app.productID
        )
    }
}

nonisolated enum AppStoreAlertText {
    static func inReviewTitle(app: String, version: String) -> String {
        String(localized: "\(app) \(version) is in review.", comment: "Banner title: Apple started reviewing a version; the placeholders are an app's name and a version such as “1.4”")
    }

    static func approvedTitle(app: String, version: String) -> String {
        String(localized: "\(app) \(version) is approved.", comment: "Banner title: Apple approved a version in its review; the placeholders are an app's name and a version")
    }

    static func approvedBody(_ version: AppStoreVersion, locale: Locale = .autoupdatingCurrent) -> String {
        switch version.releaseType {
        case .manual:
            return String(localized: "Manual release: it waits for you to release it.", comment: "Banner body: an approved version that the developer releases by hand")
        case .scheduled:
            if let date = version.earliestReleaseDate {
                return String(localized: "Release scheduled for \(UsageFormat.day(date, locale: locale)).", comment: "Banner body: the placeholder is a date such as “24 Nov”")
            }
            return String(localized: "It goes out on the App Store.", comment: "Banner body: an approved version that is released on its own")
        case .afterApproval:
            return String(localized: "It goes out on the App Store.", comment: "Banner body: an approved version that is released on its own")
        case .unknown:
            return String(localized: "Open the app’s page in Cumulus to see where it stands.", comment: "Banner body: an approved version whose way of release is not known")
        }
    }

    static func rejectedTitle(app: String, version: String) -> String {
        String(localized: "\(app) \(version) was rejected.", comment: "Banner title: Apple rejected a version in its review; the placeholders are an app's name and a version")
    }

    static func rejectedBody() -> String {
        String(localized: "The reason is in App Store Connect’s Resolution Center.", comment: "Banner body: where to read why a version was rejected")
    }

    static func liveTitle(app: String, version: String) -> String {
        String(localized: "\(app) \(version) is live.", comment: "Banner title: a version is on the App Store; the placeholders are an app's name and a version")
    }

    static func phasedCompleteTitle(version: String) -> String {
        String(localized: "The phased release of \(version) is over: every user has it.", comment: "Banner title: the placeholder is a version such as “1.4”")
    }
}
