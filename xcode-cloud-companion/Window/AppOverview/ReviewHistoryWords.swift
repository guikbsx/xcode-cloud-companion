import Foundation

/// Every sentence and short label of the history of reviews. Durations and dates are those of `AppBallWords`, so both blocks of an
/// app's page speak the same way; a sentence is one catalog entry and the part to put forward is wrapped in `**`.
nonisolated struct ReviewHistoryWords: Sendable {
    var locale: Locale = .autoupdatingCurrent
    var calendar: Calendar = .current
    var now: Date = Date()

    private var ball: AppBallWords { AppBallWords(locale: locale, calendar: calendar, now: now) }

    func day(_ date: Date) -> String { ball.day(date) }

    /// “~1 h 30”, as short as it can be for a column.
    func approximately(_ seconds: TimeInterval) -> String {
        let length = UsageFormat.compactMinutes(max(60, seconds) / 60, locale: locale)
        return "~\(length)"
    }

    private func spokenDay(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        style.locale = locale
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
    }

    // MARK: Sentence

    func lastAndWait(review: TimeInterval, wait: TimeInterval) -> String {
        let reviewLength = ball.duration(review)
        let waitLength = ball.duration(wait)
        return String(localized: LocalizedStringResource(
            "Your reviews last **~\(reviewLength)** and wait ~\(waitLength).", locale: locale,
            comment: "Sentence of the history of reviews. The first placeholder is how long a review lasts, such as “1 hr, 30 min”, the second how long it waits before starting. Put the first figure between the double asterisks, which are not shown. Keep the tildes."
        ))
    }

    func lastOnly(_ review: TimeInterval) -> String {
        let length = ball.duration(review)
        return String(localized: LocalizedStringResource(
            "Your reviews last **~\(length)**.", locale: locale,
            comment: "Sentence of the history of reviews when only the length of a review is known. The placeholder is a length such as “1 hr, 30 min”. Put the figure between the double asterisks, which are not shown."
        ))
    }

    func waitOnly(_ wait: TimeInterval) -> String {
        let length = ball.duration(wait)
        return String(localized: LocalizedStringResource(
            "Your reviews wait **~\(length)** before they start.", locale: locale,
            comment: "Sentence of the history of reviews when only the wait before a review is known. The placeholder is a length such as “6 hr”. Put the figure between the double asterisks, which are not shown."
        ))
    }

    func lastRefusal(version: String, on date: Date) -> String {
        let name = plain(version)
        let when = day(date)
        return String(localized: LocalizedStringResource(
            "Last rejection: \(name), on \(when).", locale: locale,
            comment: "Second sentence of the history of reviews: the last refusal Cumulus saw. The first placeholder is a version such as “1.3.1”, the second a date such as “Oct 28”."
        ))
    }

    var noRefusal: String {
        String(localized: LocalizedStringResource(
            "No rejection seen by Cumulus.", locale: locale,
            comment: "Second sentence of the history of reviews when Cumulus never saw App Review refuse a version. Apple does not keep past refusals, so this says only what Cumulus saw."
        ))
    }

    func measuringSince(_ date: Date, seen count: Int) -> String {
        let since = day(date)
        return String(localized: LocalizedStringResource(
            "Cumulus has measured your reviews since \(since). Seen so far: \(count).", locale: locale,
            comment: "Sentence of the history of reviews while fewer than three reviews were measured. The first placeholder is a date such as “Nov 18”, the second a number."
        ))
    }

    var nothingSeen: String {
        String(localized: LocalizedStringResource(
            "Cumulus has not seen a review yet.", locale: locale,
            comment: "Sentence of the history of reviews when the submissions are known but Cumulus saw none go through the review"
        ))
    }

    var legend: String {
        String(localized: LocalizedStringResource(
            "Times noted by Cumulus · Apple only dates the submission · approximate.", locale: locale,
            comment: "Grey note under the history of reviews. Keep the middle dots."
        ))
    }

    // MARK: Column

    var notSeen: String {
        String(localized: LocalizedStringResource("not seen", locale: locale, comment: "Under an empty bar of the history of reviews: Cumulus was not watching during that part of the trip. Very short."))
    }

    var notYet: String {
        String(localized: LocalizedStringResource("not yet", locale: locale))
    }

    var inProgress: String {
        String(localized: LocalizedStringResource("in progress", locale: locale))
    }

    func outcome(_ outcome: ReviewHistoryModel.Outcome) -> String? {
        switch outcome {
        case .approved:
            String(localized: LocalizedStringResource("approved", locale: locale, comment: "Outcome of a review in the history of reviews. Very short, lower case."))
        case .rejected:
            String(localized: LocalizedStringResource("refused", locale: locale, comment: "Outcome of a review in the history of reviews: App Review turned the version down. Very short, lower case."))
        case .canceled:
            String(localized: LocalizedStringResource("canceled", locale: locale))
        case .inProgress:
            inProgress
        case .unknown:
            nil
        }
    }

    func spoken(
        version: String, sent: Date?, wait: ReviewHistoryModel.Span?, review: ReviewHistoryModel.Span?, outcome: ReviewHistoryModel.Outcome
    ) -> String {
        var pieces = [String(localized: LocalizedStringResource("Version \(version)", locale: locale))]
        if let sent {
            let when = spokenDay(sent)
            pieces.append(String(localized: LocalizedStringResource("sent on \(when)", locale: locale, comment: "Said by VoiceOver for a submission of the history of reviews. The placeholder is a date such as “October 28”.")))
        }
        if let wait {
            let length = ball.duration(wait.seconds)
            pieces.append(String(localized: LocalizedStringResource("about \(length) of waiting", locale: locale, comment: "Said by VoiceOver for how long a submission waited before its review started. The placeholder is a length.")))
        }
        if let review {
            let length = ball.duration(review.seconds)
            pieces.append(String(localized: LocalizedStringResource("about \(length) of review", locale: locale, comment: "Said by VoiceOver for how long a review lasted. The placeholder is a length.")))
        }
        if let text = self.outcome(outcome) { pieces.append(text) }
        return pieces.joined(separator: ", ")
    }

    // MARK: Legend

    var waitKey: String {
        String(localized: LocalizedStringResource("Wait", locale: locale, comment: "Key of the history of reviews: the grey bar, from the submission to the start of the review"))
    }

    var reviewKey: String {
        String(localized: LocalizedStringResource("Review", locale: locale, comment: "Key of the history of reviews: the blue bar, the review itself"))
    }

    var medianKey: String {
        String(localized: LocalizedStringResource("Median", locale: locale, comment: "Key of the history of reviews: the thin mark on each track"))
    }
}
