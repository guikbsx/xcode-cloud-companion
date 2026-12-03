import Foundation

/// The words of a build's usage line and of the feedback under the TestFlight card.
nonisolated extension TestFlightText {
    /// What each count says, in the order of the line; a count Apple did not give is left out, never written as zero.
    static func usageParts(_ usage: TestFlightBuildUsage) -> [String] {
        if usage.installs == 0, (usage.sessions ?? 0) == 0, let invites = usage.invites, invites > 0 {
            return [String(localized: "\(invites) invited, none installed yet", comment: "Usage of a TestFlight build that testers were invited to but nobody installed. The placeholder is a number of invitations")]
        }
        var parts: [String] = []
        if let installs = usage.installs {
            parts.append(String(localized: "\(installs) installs", comment: "Usage of a TestFlight build: how many times it was installed"))
        }
        if let sessions = usage.sessions {
            parts.append(String(localized: "\(sessions) sessions", comment: "Usage of a TestFlight build: how many times testers opened it"))
        }
        if let crashes = usage.crashes {
            parts.append(String(localized: "\(crashes) crashes", comment: "Usage of a TestFlight build: how many times it crashed"))
        }
        if let feedbacks = usage.feedbacks {
            parts.append(String(localized: "\(feedbacks) feedback", comment: "Usage of a TestFlight build: how many pieces of feedback testers sent, such as “3 feedback”"))
        }
        return parts
    }

    /// “41 installs · 186 sessions · 2 crashes · 3 feedback”; nil when Apple gave no count.
    static func usageLine(_ usage: TestFlightBuildUsage, locale: Locale = .autoupdatingCurrent) -> String? {
        let parts = usageParts(usage)
        return parts.isEmpty ? nil : UsageFormat.dotted(parts, locale: locale)
    }

    /// The same counts for VoiceOver, as a sentence's list.
    static func usageSpoken(_ usage: TestFlightBuildUsage, locale: Locale = .autoupdatingCurrent) -> String? {
        let parts = usageParts(usage)
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and, width: .standard).locale(locale))
    }

    /// “iPhone 17 Pro · iOS 27.2 · build 412 · 1d”: the device, its system, the build and how long ago.
    static func feedbackMeta(_ feedback: TestFlightFeedback, now: Date, locale: Locale = .autoupdatingCurrent) -> String {
        let device = feedback.deviceModel.map(TestFlightDeviceName.name(for:))
        let system = feedback.osVersion.map { version in
            feedback.deviceModel.flatMap(TestFlightDeviceName.systemName(for:)).map { "\($0) \(version)" } ?? version
        }
        let build = feedback.buildNumber?.nilIfBlank.map { String(localized: "build \($0)", comment: "Beside a piece of tester feedback: the build number it is about") }
        let age = UsageFormat.age(since: feedback.createdDate, now: now, locale: locale)
        return UsageFormat.dotted([device, system, build, age].compactMap(\.self), locale: locale)
    }

    static func feedbackFallback(_ kind: TestFlightFeedback.Kind) -> String {
        switch kind {
        case .screenshot: String(localized: "Screenshot sent with no comment", comment: "Tester feedback with a screenshot and no text")
        case .crash: String(localized: "Crash report sent with no comment", comment: "Tester feedback that is a crash report with no text")
        }
    }

    static func feedbackKind(_ kind: TestFlightFeedback.Kind) -> String {
        switch kind {
        case .screenshot: String(localized: "Screenshot feedback", comment: "Said by VoiceOver before a piece of tester feedback that has a screenshot")
        case .crash: String(localized: "Crash feedback", comment: "Said by VoiceOver before a piece of tester feedback that is a crash report")
        }
    }
}
