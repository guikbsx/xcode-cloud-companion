import Foundation

/// Every sentence and short label of the “what people say” block. A sentence is one catalog entry; the part to put forward is
/// wrapped in `**`.
nonisolated struct ReviewsBlockWords: Sendable {
    var locale: Locale = .autoupdatingCurrent
    var calendar: Calendar = .current

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
    }

    // MARK: Figures

    func average(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(locale))
    }

    /// “+0.12”, “−0.08”: always two decimals and a sign.
    func delta(_ value: Double) -> String {
        let magnitude = abs(value).formatted(.number.precision(.fractionLength(2)).locale(locale))
        if abs(value) < VersionRatingEffect.steadyMargin { return "±" + magnitude }
        return (value > 0 ? "+" : "\u{2212}") + magnitude
    }

    func day(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.locale = locale
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    func ratings(_ count: Int) -> String {
        String(localized: LocalizedStringResource(
            "\(count) ratings", locale: locale,
            comment: "Number of ratings of an app, such as “312 ratings”. The placeholder is a number."
        ))
    }

    func reviews(_ count: Int) -> String {
        String(localized: LocalizedStringResource(
            "\(count) reviews", locale: locale,
            comment: "Number of written reviews, such as “7 reviews”. The placeholder is a number."
        ))
    }

    func reviewsSince(_ count: Int) -> String {
        String(localized: LocalizedStringResource(
            "\(count) reviews since", locale: locale,
            comment: "Under a version's pill: how many reviews were written since it came out, such as “27 reviews since”. The placeholder is a number."
        ))
    }

    func stars(_ count: Int) -> String {
        String(localized: LocalizedStringResource(
            "\(count) stars", locale: locale,
            comment: "Said by VoiceOver for the rating of a review, such as “4 stars”. The placeholder is a number."
        ))
    }

    func span(days: Int) -> String {
        if days < 14 {
            return String(localized: LocalizedStringResource("\(days) days", locale: locale, comment: "A length of time such as “10 days”. The placeholder is a number."))
        }
        if days < 60 {
            let weeks = days / 7
            return String(localized: LocalizedStringResource("\(weeks) weeks", locale: locale, comment: "A length of time such as “3 weeks”. The placeholder is a number."))
        }
        let months = days / 30
        return String(localized: LocalizedStringResource("\(months) months", locale: locale, comment: "A length of time such as “4 months”. The placeholder is a number."))
    }

    // MARK: Headline and subtitle

    func complaintsStopped(topic: String) -> String {
        let name = plain(topic)
        return String(localized: LocalizedStringResource(
            "**Complaints about “\(name)” have stopped.**", locale: locale,
            comment: "Second half of the headline of an app's reviews, after a sentence about the rating going up. The placeholder is the name of a topic of the reviews, such as “iPad”. Keep the double asterisks around the whole sentence, they are not shown."
        ))
    }

    func complaintsAreNew(topic: String) -> String {
        let name = plain(topic)
        return String(localized: LocalizedStringResource(
            "**Complaints about “\(name)” are new.**", locale: locale,
            comment: "Second half of the headline of an app's reviews, when a topic of low-rated reviews appeared with the latest version. The placeholder is the name of a topic, such as “iCloud sync”. Keep the double asterisks around the whole sentence, they are not shown."
        ))
    }

    func subtitle(country: String, average: Double, ratings count: Int, change: Double?, days: Int) -> String {
        let figures = String(localized: LocalizedStringResource(
            "\(country): \(self.average(average)) from \(ratings(count))", locale: locale,
            comment: "Line under the headline of an app's reviews. The first placeholder is the country the rating is read in, the second the average out of 5, the third the number of ratings such as “312 ratings”."
        ))
        guard let change else { return figures + "." }
        let moved = String(localized: LocalizedStringResource(
            "\(delta(change)) over \(span(days: days))", locale: locale,
            comment: "End of the line under the headline of an app's reviews: how much the average moved and over how long, such as “+0.12 over 3 weeks”."
        ))
        return figures + " · " + moved + "."
    }

    func figure(average: Double, ratings count: Int) -> String {
        "\(self.average(average)) · \(ratings(count))"
    }

    // MARK: Versions

    func versionPill(_ version: String) -> String {
        plain(version)
    }

    func versionSpoken(version: String, delta change: Double?, reviews count: Int) -> String {
        let name = plain(version)
        var parts = [String(localized: LocalizedStringResource("Version \(name)", locale: locale, comment: "Said by VoiceOver for a version's pill, such as “Version 1.4”."))]
        if let change {
            let figure = abs(change).formatted(.number.precision(.fractionLength(2)).locale(locale))
            if change >= VersionRatingEffect.steadyMargin {
                parts.append(String(localized: LocalizedStringResource("rating up \(figure)", locale: locale, comment: "Said by VoiceOver for a version's pill: the average went up by this much.")))
            } else if change <= -VersionRatingEffect.steadyMargin {
                parts.append(String(localized: LocalizedStringResource("rating down \(figure)", locale: locale, comment: "Said by VoiceOver for a version's pill: the average went down by this much.")))
            } else {
                parts.append(String(localized: LocalizedStringResource("rating unchanged", locale: locale, comment: "Said by VoiceOver for a version's pill: the average hardly moved.")))
            }
        }
        parts.append(reviewsSince(count))
        return parts.joined(separator: ", ")
    }

    // MARK: Topics

    var topicsKicker: String {
        String(localized: LocalizedStringResource("What people say", locale: locale, comment: "Small title above the topics of an app's reviews."))
    }

    var latestKicker: String {
        String(localized: LocalizedStringResource("Latest reviews", locale: locale, comment: "Small title above the most recent written reviews of an app."))
    }

    var groupedNote: String {
        String(localized: LocalizedStringResource(
            "Grouped on this Mac by Apple Intelligence · may contain errors", locale: locale,
            comment: "Note under the topics of an app's reviews: the grouping is written on the Mac by the on-device model and can be wrong."
        ))
    }

    func newSince(_ version: String) -> String {
        let name = plain(version)
        return String(localized: LocalizedStringResource("new since \(name)", locale: locale, comment: "Trend of a topic of reviews: none of its reviews is older than the latest version. The placeholder is the version, such as “1.4”."))
    }

    func noneSince(_ version: String) -> String {
        let name = plain(version)
        return String(localized: LocalizedStringResource("none since \(name)", locale: locale, comment: "Trend of a topic of reviews: all of its reviews are older than the latest version. The placeholder is the version, such as “1.4”."))
    }

    func quote(_ text: String) -> String {
        "\u{201C}\(text)\u{201D}"
    }

    func topicSpoken(name: String, count: Int, average: Double?, trend: String?) -> String {
        var parts = [name, reviews(count)]
        if let average {
            let figure = self.average(average)
            parts.append(String(localized: LocalizedStringResource("average rating \(figure)", locale: locale, comment: "Said by VoiceOver for a topic of reviews, such as “average rating 3.4”. The placeholder is the average out of 5.")))
        }
        if let trend { parts.append(trend) }
        return parts.joined(separator: ", ")
    }

    func empty(country: String) -> String {
        String(localized: LocalizedStringResource(
            "No written reviews yet (\(country)).", locale: locale,
            comment: "Shown under an app's rating when nobody wrote a review in the country chosen. The placeholder is the country's name."
        ))
    }

    var replyAction: String {
        String(localized: LocalizedStringResource("Reply in App Store Connect", locale: locale, comment: "Link under the reviews of a topic: replies are written in App Store Connect."))
    }

    // MARK: Reviews

    func reviewMeta(nickname: String?, country: String?, date: Date?) -> String {
        [nickname, country, date.map(day)].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Apple's summary

    var summaryKicker: String {
        String(localized: LocalizedStringResource("Apple’s summary", locale: locale, comment: "Small title above the summary of an app's reviews that Apple writes."))
    }

    func summarySpoken(_ text: String) -> String {
        let label = summaryKicker
        return "\(label): \(text)"
    }
}
