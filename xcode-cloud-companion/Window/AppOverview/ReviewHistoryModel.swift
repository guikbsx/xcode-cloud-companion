import Foundation

/// The history of an app's reviews: a sentence that says how long they last and wait, then one column per trip through the review.
/// Pure: it reads what Cumulus saw (`AppStoreAppReading`) and asks Apple for nothing. A past refusal cannot be read from Apple, so
/// only the refusals Cumulus saw are told, and a part of a trip it did not see is a hole, never a zero.
nonisolated struct ReviewHistoryModel: Equatable, Sendable {
    static let columnLimit = 6
    static let narrowColumnLimit = 4
    /// The shortest a bar is drawn, so a very short time still shows.
    static let minimumFraction = 0.05

    enum Outcome: Equatable, Sendable {
        case approved, rejected, canceled, inProgress
        /// A submission seen only when it was already finished.
        case unknown
    }

    /// A length of time and whether it is still running.
    struct Span: Equatable, Sendable {
        let seconds: TimeInterval
        let isOngoing: Bool
    }

    struct Column: Identifiable, Equatable, Sendable {
        let id: String
        let version: String
        let sent: Date?
        let sentText: String?
        let outcome: Outcome
        let wait: Span?
        let review: Span?
        let waitText: String
        let reviewText: String
        let outcomeText: String?
        let spoken: String
    }

    struct Placed: Identifiable, Equatable, Sendable {
        let column: Column
        /// Fractions of each track; nil is a hole.
        let waitFraction: Double?
        let reviewFraction: Double?

        var id: String { column.id }
    }

    /// What is drawn for a width: the columns, each track on its own scale, and the median of each.
    struct Layout: Equatable, Sendable {
        let columns: [Placed]
        let waitMedian: Double?
        let reviewMedian: Double?
    }

    let columns: [Column]
    let sentence: [OverviewHeadline.Part]
    let legend: String
    let waitUsual: TimeInterval?
    let reviewUsual: TimeInterval?

    var isVisible: Bool { !columns.isEmpty }
    var sentenceText: String { sentence.map(\.text).joined() }

    static func make(
        reading: AppStoreAppReading?, isForbidden: Bool, now: Date, locale: Locale = .autoupdatingCurrent, calendar: Calendar = .current
    ) -> ReviewHistoryModel? {
        guard !isForbidden, let reading else { return nil }
        let words = ReviewHistoryWords(locale: locale, calendar: calendar, now: now)
        let columns = Self.columns(of: reading, words: words, now: now).suffix(columnLimit)
        guard !columns.isEmpty else { return nil }
        let usual = AppStoreReviewTimes.usual(from: reading.cycles)
        return ReviewHistoryModel(
            columns: Array(columns), sentence: sentence(reading: reading, usual: usual, words: words), legend: words.legend,
            waitUsual: usual.waiting?.median, reviewUsual: usual.review?.median
        )
    }

    /// The `limit` most recent columns, each track scaled so its longest time fills it: a review of an hour stays readable next to a
    /// wait of fifteen minutes. The medians are kept inside their track.
    func layout(limit: Int) -> Layout {
        let shown = Array(columns.suffix(limit))
        let waitScale = max(shown.compactMap { $0.wait?.seconds }.max() ?? 0, waitUsual ?? 0)
        let reviewScale = max(shown.compactMap { $0.review?.seconds }.max() ?? 0, reviewUsual ?? 0)
        func fraction(_ span: Span?, _ scale: TimeInterval) -> Double? {
            guard let span, scale > 0 else { return nil }
            return min(1, max(Self.minimumFraction, span.seconds / scale))
        }
        return Layout(
            columns: shown.map { Placed(column: $0, waitFraction: fraction($0.wait, waitScale), reviewFraction: fraction($0.review, reviewScale)) },
            waitMedian: waitUsual.flatMap { waitScale > 0 ? min(1, $0 / waitScale) : nil },
            reviewMedian: reviewUsual.flatMap { reviewScale > 0 ? min(1, $0 / reviewScale) : nil }
        )
    }

    // MARK: Columns

    private struct Keyed {
        let when: Date
        let column: Column
    }

    private static func columns(of reading: AppStoreAppReading, words: ReviewHistoryWords, now: Date) -> [Column] {
        var keyed: [Keyed] = []
        for cycle in reading.cycles {
            guard let version = reading.version(id: cycle.versionID) else { continue }
            let submission = cycle.submissionID.flatMap { id in reading.submissions.first { $0.id == id } }
            let when = cycle.submittedDate ?? cycle.waitingSeenAt ?? cycle.inReviewSeenAt ?? cycle.endSeenAt ?? .distantPast
            keyed.append(Keyed(when: when, column: column(of: cycle, version: version, submission: submission, words: words, now: now)))
        }
        let tripped = Set(reading.cycles.compactMap(\.submissionID))
        for submission in reading.submissions where submission.state == .complete && !tripped.contains(submission.id) {
            guard let sent = submission.submittedDate, let versionID = submission.versionID, let version = reading.version(id: versionID) else { continue }
            let outcome: Outcome = submission.wasCanceledOrReplaced ? .canceled : submission.items.contains { $0.state == .approved } ? .approved : .unknown
            keyed.append(Keyed(when: sent, column: assemble(
                id: submission.id, version: version.versionString, sent: sent, outcome: outcome, wait: nil, review: nil, words: words
            )))
        }
        return keyed.sorted { $0.when < $1.when }.map(\.column)
    }

    private static func column(
        of cycle: AppStoreReviewCycle, version: AppStoreVersion, submission: ReviewSubmission?, words: ReviewHistoryWords, now: Date
    ) -> Column {
        let outcome: Outcome
        switch cycle.outcome {
        case .rejected: outcome = .rejected
        case .approved: outcome = .approved
        case nil: outcome = submission?.wasCanceledOrReplaced == true ? .canceled : cycle.isOpen ? .inProgress : .unknown
        }
        let measure = AppStoreReviewTimes.measures(of: [cycle]).first
        var wait = measure?.waiting.map { Span(seconds: $0, isOngoing: false) }
        var review = measure?.review.map { Span(seconds: $0, isOngoing: false) }
        if outcome == .inProgress {
            if let started = cycle.inReviewSeenAt {
                review = Span(seconds: max(0, now.timeIntervalSince(started)), isOngoing: true)
            } else if let sent = cycle.submittedDate {
                wait = Span(seconds: max(0, now.timeIntervalSince(sent)), isOngoing: true)
            }
        }
        return assemble(id: cycle.id, version: version.versionString, sent: cycle.submittedDate, outcome: outcome, wait: wait, review: review, words: words)
    }

    private static func assemble(
        id: String, version: String, sent: Date?, outcome: Outcome, wait: Span?, review: Span?, words: ReviewHistoryWords
    ) -> Column {
        let holeText = outcome == .inProgress ? words.notYet : words.notSeen
        let waitText = wait.map { $0.isOngoing ? words.inProgress : words.approximately($0.seconds) } ?? holeText
        let reviewText = review.map { $0.isOngoing ? words.inProgress : words.approximately($0.seconds) } ?? holeText
        return Column(
            id: id, version: version, sent: sent, sentText: sent.map(words.day), outcome: outcome, wait: wait, review: review,
            waitText: waitText, reviewText: reviewText, outcomeText: words.outcome(outcome),
            spoken: words.spoken(version: version, sent: sent, wait: wait, review: review, outcome: outcome)
        )
    }

    // MARK: Sentence

    private static func sentence(
        reading: AppStoreAppReading, usual: (waiting: AppStoreReviewTimes.Usual?, review: AppStoreReviewTimes.Usual?), words: ReviewHistoryWords
    ) -> [OverviewHeadline.Part] {
        let measured = AppStoreReviewTimes.measures(of: reading.cycles).count
        let marked: String
        if usual.review != nil || usual.waiting != nil {
            var text: String
            switch (usual.review, usual.waiting) {
            case let (review?, waiting?): text = words.lastAndWait(review: review.median, wait: waiting.median)
            case let (review?, nil): text = words.lastOnly(review.median)
            case let (nil, waiting?): text = words.waitOnly(waiting.median)
            case (nil, nil): text = ""
            }
            let refused = reading.cycles.filter { $0.outcome == .rejected }.max { ($0.endSeenAt ?? .distantPast) < ($1.endSeenAt ?? .distantPast) }
            if let refused, let date = refused.endSeenAt, let version = reading.version(id: refused.versionID) {
                text += " " + words.lastRefusal(version: version.versionString, on: date)
            } else {
                text += " " + words.noRefusal
            }
            marked = text
        } else if measured > 0, let since = firstSeen(in: reading.cycles) {
            marked = words.measuringSince(since, seen: measured)
        } else {
            marked = words.nothingSeen
        }
        return OverviewHeadlineWords.parts(of: marked)
    }

    private static func firstSeen(in cycles: [AppStoreReviewCycle]) -> Date? {
        cycles.flatMap { [$0.waitingSeenAt, $0.inReviewSeenAt, $0.endSeenAt] }.compactMap { $0 }.min()
    }
}
