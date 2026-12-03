import Foundation

/// “Who has the ball” at the top of an app's page: what waits for the developer and what is in Apple's hands, each thing with its
/// conclusion, its proof and a time. Pure: it reads the last reading of the App Store and the usual review times, and asks Apple
/// for nothing.
nonisolated struct AppBallModel: Equatable, Sendable {
    /// Lines in a column before “and 2 more”.
    static let maximumRows = 5
    /// Where the full width of the bar of usual times ends: the longest usual time sits at 90 %, so a longer one can show beyond it.
    static let meterScale = 0.9
    /// The share of users a phased release has reached on each of its seven days.
    static let phasedShares: [Double] = [0.01, 0.02, 0.05, 0.10, 0.20, 0.50, 1.0]

    enum Content: Equatable, Sendable {
        /// No block: nothing to ask the App Store about, or nothing read.
        case hidden
        /// The first reading of an app that has no cache.
        case loading
        /// Apple says the key cannot read the App Store.
        case forbidden
        case board
    }

    enum Glyph: Equatable, Sendable {
        case waiting, inReview, processing, event, items, phased, rejected, ready, notSent, check
    }

    struct Title: Equatable, Sendable {
        let parts: [OverviewHeadline.Part]
        let tone: OverviewHeadline.Tone

        var text: String { parts.map(\.text).joined() }
    }

    /// The range of the last measures as a bar, and where this one stands in it. Positions are fractions of the width.
    struct Meter: Equatable, Sendable {
        let shortest: String
        let longest: String
        let barStart: Double
        let barEnd: Double
        let marker: Double
        /// Past the longest of the last measures: the dot leaves the bar.
        let isBeyond: Bool
        let caption: String
    }

    /// The seven steps of a phased release.
    struct Steps: Equatable, Sendable {
        static let count = 7
        let day: Int
        let isPaused: Bool
    }

    enum Action: Equatable, Sendable {
        case openAppStoreConnect
    }

    struct Row: Identifiable, Equatable, Sendable {
        let id: String
        let glyph: Glyph
        let tone: OverviewHeadline.Tone
        let conclusion: String
        let proof: String?
        /// The one grey sentence under the proof of a review in progress.
        let comparison: String?
        let trailing: String?
        let meter: Meter?
        let steps: Steps?
        let action: Action?
        /// What VoiceOver says for the whole line.
        let spoken: String
        /// When the thing began, to put the longest-lasting first; nil sorts last.
        let since: Date?
    }

    /// What the reviews say, once the reviews have been grouped by topic (XCO-216): a topic that appeared since the last version.
    struct Watch: Equatable, Sendable {
        /// What a click scrolls the page to.
        let id: String
        let topic: String
        let reviewCount: Int
        let averageRating: Double
        let isNewSinceLastVersion: Bool

        /// A topic is worth a line only when it is new and rated three or less.
        var isWorthWatching: Bool { isNewSinceLastVersion && averageRating <= 3 }
    }

    struct WatchLine: Equatable, Sendable {
        let id: String
        let text: String
    }

    struct Reassurance: Equatable, Sendable {
        let text: String
        let next: String?
    }

    let content: Content
    let title: Title
    let forYou: [Row]
    let forYouMore: Int
    let atApple: [Row]
    let atAppleMore: Int
    let reassurance: Reassurance?
    let nothingAtApple: String
    let watchLine: WatchLine?
    let source: String
    /// The lines of the columns, to show them or the title alone.
    var hasColumns: Bool { content == .board && !(forYou.isEmpty && atApple.isEmpty) }

    static func make(
        reading: AppStoreAppReading?, isReading: Bool, isForbidden: Bool, watch: Watch? = nil, now: Date,
        locale: Locale = .autoupdatingCurrent, calendar: Calendar = .current
    ) -> AppBallModel {
        let words = AppBallWords(locale: locale, calendar: calendar, now: now)
        if isForbidden { return empty(.forbidden, words: words) }
        guard let reading else {
            return SkeletonRules.appBall(hasReading: false, isReading: isReading) ? placeholder(words: words) : empty(.hidden, words: words)
        }
        guard !reading.versions.isEmpty || !reading.submissions.isEmpty else { return empty(.hidden, words: words) }

        let builder = Builder(reading: reading, words: words, now: now)
        let mine = builder.forYou()
        let theirs = builder.atApple()
        let limit = maximumRows
        let watchLine = (watch?.isWorthWatching ?? false) ? watch.map {
            WatchLine(id: $0.id, text: words.watch(topic: $0.topic, reviews: $0.reviewCount, rating: $0.averageRating))
        } : nil
        return AppBallModel(
            content: .board, title: title(forYou: mine, atApple: theirs, words: words),
            forYou: Array(mine.prefix(limit)), forYouMore: max(0, mine.count - limit),
            atApple: Array(theirs.prefix(limit)), atAppleMore: max(0, theirs.count - limit),
            reassurance: mine.isEmpty && !theirs.isEmpty ? Reassurance(text: words.nothingToDo, next: builder.nextForYou()) : nil,
            nothingAtApple: words.nothingAtApple, watchLine: watchLine, source: words.source
        )
    }

    private static func title(forYou: [Row], atApple: [Row], words: AppBallWords) -> Title {
        if !forYou.isEmpty {
            let refused = forYou.contains { $0.glyph == .rejected }
            return Title(parts: OverviewHeadlineWords.parts(of: words.youHaveThings(forYou.count)), tone: refused ? .alert : .active)
        }
        if !atApple.isEmpty {
            return Title(parts: OverviewHeadlineWords.parts(of: words.appleHasThings(atApple.count)), tone: .neutral)
        }
        return Title(parts: OverviewHeadlineWords.parts(of: words.nothingAnywhere), tone: .neutral)
    }

    private static func empty(_ content: Content, words: AppBallWords) -> AppBallModel {
        AppBallModel(
            content: content, title: title(forYou: [], atApple: [], words: words), forYou: [], forYouMore: 0, atApple: [], atAppleMore: 0,
            reassurance: nil, nothingAtApple: words.nothingAtApple, watchLine: nil, source: words.source
        )
    }

    /// A board of typical length, drawn as a skeleton while the first reading is under way.
    static func placeholder(words: AppBallWords = AppBallWords()) -> AppBallModel {
        func row(_ id: String, _ glyph: Glyph) -> Row {
            Row(
                id: id, glyph: glyph, tone: .neutral, conclusion: "1.4 (412) is waiting for review.", proof: "Sent yesterday 18:40, in review since 09:05.",
                comparison: nil, trailing: "end ~11:30", meter: nil, steps: nil, action: nil, spoken: "", since: nil
            )
        }
        return AppBallModel(
            content: .loading, title: Title(parts: OverviewHeadlineWords.parts(of: "Nothing is waiting for you. Apple has **2 things** in hand."), tone: .neutral),
            forYou: [row("p1", .ready)], forYouMore: 0, atApple: [row("p2", .inReview), row("p3", .phased)], atAppleMore: 0,
            reassurance: nil, nothingAtApple: words.nothingAtApple, watchLine: nil, source: words.source
        )
    }

    /// The forbidden and the hidden states have no row; the loading one is a skeleton.
    var isForbidden: Bool { content == .forbidden }
}

// MARK: - Rows

private nonisolated struct Builder {
    let reading: AppStoreAppReading
    let words: AppBallWords
    let now: Date

    private var times: (waiting: AppStoreReviewTimes.Usual?, review: AppStoreReviewTimes.Usual?) {
        AppStoreReviewTimes.usual(from: reading.cycles)
    }

    private func label(_ version: AppStoreVersion) -> String {
        version.buildNumber.map { "\(version.versionString) (\($0))" } ?? version.versionString
    }

    private func phase(_ version: AppStoreVersion) -> AppStoreReviewPhase? {
        AppStoreReviewPhase.of(version, submissions: reading.submissions)
    }

    /// A version a newer one of the same platform has taken the place of: its refusal is old news.
    private func isSuperseded(_ version: AppStoreVersion) -> Bool {
        guard let index = reading.versions.firstIndex(where: { $0.id == version.id }) else { return false }
        return reading.versions[..<index].contains { $0.platform == version.platform }
    }

    private func sort(_ rows: [AppBallModel.Row]) -> [AppBallModel.Row] {
        rows.sorted { lhs, rhs in
            switch (lhs.since, rhs.since) {
            case (let a?, let b?) where a != b: a < b
            case (.some, nil): true
            case (nil, .some): false
            default: lhs.id < rhs.id
            }
        }
    }

    // MARK: For you

    func forYou() -> [AppBallModel.Row] {
        var rows: [AppBallModel.Row] = []
        var notSentPlatforms: Set<String> = []
        for version in reading.versions {
            let seen = reading.observations[version.id]
            switch phase(version) {
            case .rejected where !isSuperseded(version):
                let proof = seen?.rejectedSeenAt.map(words.rejectedAt)
                rows.append(row(
                    id: "rejected-\(version.id)", glyph: .rejected, tone: .alert, conclusion: words.rejected(version.versionString), proof: proof,
                    action: .openAppStoreConnect, since: seen?.rejectedSeenAt
                ))
            case .approved where version.state == .pendingDeveloperRelease:
                let proof = seen?.approvedSeenAt.map(words.approved)
                rows.append(row(
                    id: "ready-\(version.id)", glyph: .ready, tone: .good, conclusion: words.ready(version.versionString), proof: proof,
                    since: seen?.approvedSeenAt
                ))
            default:
                if version.state == .prepareForSubmission, let build = version.buildNumber, !notSentPlatforms.contains(version.platform ?? "") {
                    notSentPlatforms.insert(version.platform ?? "")
                    rows.append(row(
                        id: "not-sent-\(version.id)", glyph: .notSent, tone: .neutral, conclusion: words.notSent(version.versionString),
                        proof: words.buildAttached(build), since: version.createdDate
                    ))
                }
            }
        }
        return sort(rows)
    }

    /// The next thing the developer will have to do, when it can be told: a version that Apple holds and that is released by hand.
    func nextForYou() -> String? {
        reading.versions.first { version in
            guard version.releaseType == .manual else { return false }
            let phase = phase(version)
            return phase == .waiting || phase == .inReview
        }.map { words.nextForYou($0.versionString) }
    }

    // MARK: At Apple

    func atApple() -> [AppBallModel.Row] {
        var rows: [AppBallModel.Row] = []
        for version in reading.versions {
            switch phase(version) {
            case .waiting: rows.append(waitingRow(version))
            case .inReview: rows.append(inReviewRow(version))
            case .approved where version.state != .pendingDeveloperRelease:
                let approved = reading.observations[version.id]?.approvedSeenAt
                rows.append(row(
                    id: "processing-\(version.id)", glyph: .processing, tone: .neutral, conclusion: words.processing(label(version)),
                    proof: approved.map(words.approved), since: approved
                ))
            default: break
            }
            if let phased = version.phasedRelease, phased.state == .active || phased.state == .paused {
                rows.append(phasedRow(version, phased))
            }
        }
        rows += itemRows()
        return sort(rows)
    }

    private struct Timing {
        var trailing: String?
        var meter: AppBallModel.Meter?
        var spoken: String?
        var isLonger = false
    }

    private func timing(usual: AppStoreReviewTimes.Usual?, start: Date?, caption: (Int, TimeInterval) -> String) -> Timing {
        guard let start else { return Timing() }
        let elapsed = max(0, now.timeIntervalSince(start))
        guard let usual else { return Timing(trailing: words.elapsed(elapsed), spoken: words.spokenElapsed(elapsed)) }
        let scale = usual.longest / AppBallModel.meterScale
        let isBeyond = elapsed > usual.longest
        let meter = AppBallModel.Meter(
            shortest: words.duration(usual.shortest), longest: words.duration(usual.longest),
            barStart: min(usual.shortest / scale, AppBallModel.meterScale), barEnd: AppBallModel.meterScale,
            marker: min(elapsed / scale, 0.97), isBeyond: isBeyond, caption: caption(usual.count, elapsed)
        )
        if let end = usual.probableEnd(start: start, now: now) {
            return Timing(trailing: words.end(end), meter: meter, spoken: words.spokenEnd(end))
        }
        return Timing(trailing: words.elapsed(elapsed), meter: meter, spoken: words.spokenElapsed(elapsed), isLonger: isBeyond)
    }

    private func waitingRow(_ version: AppStoreVersion) -> AppBallModel.Row {
        let seen = reading.observations[version.id]
        let submitted = ReviewSubmission.current(for: version.id, in: reading.submissions)?.submittedDate
        let start = submitted ?? seen?.waitingSeenAt
        let timing = timing(usual: times.waiting, start: start) { words.waitsCaption(count: $0, elapsed: $1) }
        var proof = submitted.map(words.sent) ?? seen?.waitingSeenAt.map(words.waitingSince)
        if timing.isLonger, let median = times.waiting?.median {
            proof = [proof, words.longerThanUsual(median)].compactMap(\.self).joined(separator: " ")
        }
        return row(
            id: "waiting-\(version.id)", glyph: .waiting, tone: .neutral, conclusion: words.waiting(label(version)), proof: proof,
            timing: timing, since: start
        )
    }

    private func inReviewRow(_ version: AppStoreVersion) -> AppBallModel.Row {
        let seen = reading.observations[version.id]
        let submitted = ReviewSubmission.current(for: version.id, in: reading.submissions)?.submittedDate
        let start = seen?.inReviewSeenAt ?? reading.cycles.last { $0.versionID == version.id && $0.isOpen }?.inReviewSeenAt
        let timing = timing(usual: times.review, start: start) { words.reviewsCaption(count: $0, elapsed: $1) }
        var proof: String?
        switch (submitted, start) {
        case (let sent?, let start?): proof = words.sentInReview(sent: sent, since: start)
        case (nil, let start?): proof = words.inReviewSince(start)
        case (let sent?, nil): proof = words.sent(sent)
        case (nil, nil): proof = nil
        }
        if timing.isLonger, let median = times.review?.median {
            proof = [proof, words.longerThanUsual(median)].compactMap(\.self).joined(separator: " ")
        }
        var comparison: String?
        if let start, let usual = times.review {
            let elapsed = max(0, now.timeIntervalSince(start))
            comparison = elapsed > usual.longest
                ? words.runningLonger(usual: usual.median, ratio: elapsed / usual.median)
                : words.withinTheNorm(usual: usual.median)
        }
        return row(
            id: "review-\(version.id)", glyph: .inReview, tone: .neutral, conclusion: words.inReview(label(version)), proof: proof,
            comparison: comparison, timing: timing, since: start ?? submitted
        )
    }

    private func phasedRow(_ version: AppStoreVersion, _ phased: AppStorePhasedRelease) -> AppBallModel.Row {
        let name = version.versionString
        let day = phased.currentDayNumber.map { min(max($0, 1), AppBallModel.Steps.count) }
        let share = day.map { AppBallModel.phasedShares[$0 - 1] }
        let isPaused = phased.state == .paused
        let conclusion: String
        var proof: String?
        var trailing: String?
        switch (isPaused, day, share) {
        case (true, _, _):
            conclusion = words.phasedPaused(name)
            if let day, let share { proof = words.pausedProof(day: day, fraction: share, start: phased.startDate) }
        case (false, let day?, let share?):
            conclusion = words.phased(name, reaching: share)
            proof = words.phasedProof(day: day, start: phased.startDate)
            trailing = phased.startDate.map {
                words.phasedEnd(fraction: 1, on: words.calendar.date(byAdding: .day, value: AppBallModel.Steps.count, to: $0) ?? $0)
            }
        default:
            conclusion = words.phasedUnderWay(name)
            proof = phased.startDate.map(words.phasedStarted)
        }
        return row(
            id: "phased-\(version.id)", glyph: .phased, tone: isPaused ? .warning : .neutral, conclusion: conclusion, proof: proof, trailing: trailing,
            steps: day.map { AppBallModel.Steps(day: $0, isPaused: isPaused) }, since: phased.startDate
        )
    }

    /// The items of the submissions that wait, one line for each event, page or test, and one for the items nothing names.
    private func itemRows() -> [AppBallModel.Row] {
        var rows: [AppBallModel.Row] = []
        for submission in reading.submissions where submission.state == .waitingForReview {
            let pending = submission.items.filter { [.readyForReview, .unknown].contains($0.state) }
            let proof = submission.versionID.flatMap { reading.version(id: $0) }.map { words.sentWith($0.versionString) }
                ?? submission.submittedDate.map(words.submitted)
            var others = 0
            for item in pending {
                let conclusion: String
                let glyph: AppBallModel.Glyph
                switch item.kind {
                case .event:
                    guard let name = item.eventName else { others += 1; continue }
                    conclusion = words.eventWaiting(name)
                    glyph = .event
                case .productPage:
                    conclusion = words.pageWaiting
                    glyph = .items
                case .experiment:
                    conclusion = words.experimentWaiting
                    glyph = .items
                case .other: others += 1; continue
                case .version, .unnamed: continue
                }
                rows.append(row(id: "item-\(item.id)", glyph: glyph, tone: .neutral, conclusion: conclusion, proof: proof, since: submission.submittedDate))
            }
            if others > 0 {
                rows.append(row(
                    id: "items-other-\(submission.id)", glyph: .items, tone: .neutral, conclusion: words.othersWaiting(others), proof: proof,
                    since: submission.submittedDate
                ))
            }
        }
        return rows
    }

    // MARK: Assembly

    private func row(
        id: String, glyph: AppBallModel.Glyph, tone: OverviewHeadline.Tone, conclusion: String, proof: String?, comparison: String? = nil,
        trailing: String? = nil, steps: AppBallModel.Steps? = nil, action: AppBallModel.Action? = nil, since: Date?
    ) -> AppBallModel.Row {
        let spoken = [conclusion, proof, comparison, trailing].compactMap(\.self).joined(separator: " ")
        return AppBallModel.Row(
            id: id, glyph: glyph, tone: tone, conclusion: conclusion, proof: proof, comparison: comparison, trailing: trailing, meter: nil,
            steps: steps, action: action, spoken: spoken, since: since
        )
    }

    private func row(
        id: String, glyph: AppBallModel.Glyph, tone: OverviewHeadline.Tone, conclusion: String, proof: String?, comparison: String? = nil,
        timing: Timing, since: Date?
    ) -> AppBallModel.Row {
        let spoken = [conclusion, proof, comparison, timing.spoken].compactMap(\.self).joined(separator: " ")
        return AppBallModel.Row(
            id: id, glyph: glyph, tone: tone, conclusion: conclusion, proof: proof, comparison: comparison, trailing: timing.trailing,
            meter: timing.meter, steps: nil, action: nil, spoken: spoken, since: since
        )
    }
}
