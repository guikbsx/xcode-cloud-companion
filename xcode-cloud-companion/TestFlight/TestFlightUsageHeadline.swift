import Foundation

/// The sentence that opens the TestFlight card: the newest build in test against the one before it, in crashes for 100 sessions.
nonisolated struct TestFlightUsageHeadline: Sendable, Equatable {
    enum Tone: Sendable, Equatable {
        case neutral, better, worse
    }

    let text: String
    let tone: Tone

    /// Under this many sessions a crash rate says nothing.
    static let minimumSessions = 20

    /// The comparison needs both builds to have `minimumSessions` and a crash count, and their rates, rounded to whole crashes for
    /// 100 sessions as the sentence says them, to differ. Otherwise the sentence counts who installed the newest build; with no install,
    /// there is none.
    static func make(builds: [TestFlightBuild], usages: [String: TestFlightBuildUsage], now: Date) -> TestFlightUsageHeadline? {
        let ordered = builds.sorted { ($0.uploadedDate ?? .distantPast) > ($1.uploadedDate ?? .distantPast) }
        guard let latestIndex = ordered.firstIndex(where: { !$0.isExpired(at: now) && usages[$0.id] != nil }),
              let latestUsage = usages[ordered[latestIndex].id]
        else { return nil }
        let latest = ordered[latestIndex]
        if let previous = ordered.dropFirst(latestIndex + 1).first(where: { usages[$0.id] != nil }), let previousUsage = usages[previous.id],
           let latestRate = rate(of: latestUsage), let previousRate = rate(of: previousUsage), latestRate != previousRate {
            let words = Words.comparison(latest: reference(latest), previous: reference(previous), latestRate: latestRate, previousRate: previousRate)
            return TestFlightUsageHeadline(text: words, tone: latestRate < previousRate ? .better : .worse)
        }
        guard let installs = latestUsage.installs, installs > 0 else { return nil }
        return TestFlightUsageHeadline(text: Words.installed(count: installs, build: reference(latest)), tone: .neutral)
    }

    /// Crashes for 100 sessions, as a whole number; nil without enough sessions or without a crash count.
    static func rate(of usage: TestFlightBuildUsage) -> Int? {
        guard let sessions = usage.sessions, sessions >= minimumSessions, let crashes = usage.crashes else { return nil }
        return Int((Double(crashes) * 100 / Double(sessions)).rounded())
    }

    static func reference(_ build: TestFlightBuild) -> String {
        build.buildNumber?.nilIfBlank ?? build.label
    }

    /// Typical lengths, for the card's skeleton.
    static let placeholder = TestFlightUsageHeadline(text: "Build 412 crashes less than 409: 1 crash per 100 sessions, versus 3.", tone: .neutral)

    enum Words {
        static func comparison(latest: String, previous: String, latestRate: Int, previousRate: Int) -> String {
            let against = previousRate.formatted()
            if latestRate < previousRate {
                return String(localized: "Build \(latest) crashes less than \(previous): \(latestRate) crashes per 100 sessions, versus \(against).", comment: "Headline of the TestFlight card. The first two placeholders are build numbers, the third is the newer build's crashes for 100 sessions, the last the older build's")
            }
            return String(localized: "Build \(latest) crashes more than \(previous): \(latestRate) crashes per 100 sessions, versus \(against).", comment: "Headline of the TestFlight card, when the newer build crashes more. Placeholders as in the sentence that says it crashes less")
        }

        static func installed(count: Int, build: String) -> String {
            String(localized: "\(count) testers installed build \(build).", comment: "Headline of the TestFlight card when there is nothing to compare: the first placeholder is a number of installs, the second a build number")
        }
    }
}
