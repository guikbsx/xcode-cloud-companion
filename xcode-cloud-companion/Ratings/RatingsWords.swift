import Foundation

/// Every sentence of the ratings headline, one catalog entry each: the part to put forward is between `**`.
nonisolated struct RatingsWords: Sendable {
    var locale: Locale = .autoupdatingCurrent
    var calendar: Calendar = .current

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
    }

    /// The day, with the year only when it is not this one.
    func day(_ date: Date, now: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) { style = style.year() }
        style.locale = locale
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    func sentence(for kind: RatingsHeadline.Kind, appName: String, now: Date = Date()) -> String {
        let app = plain(appName)
        switch kind {
        case .notInStore:
            return String(localized: LocalizedStringResource(
                "\(app) is **not on the App Store** of this country.", locale: locale,
                comment: "Headline of an app’s ratings when the app is not sold in the country chosen for its rating. The placeholder is the app’s name. Put the words for “not on the App Store” between the double asterisks, which are not shown."
            ))
        case .notRated:
            return String(localized: LocalizedStringResource(
                "No one has **rated** \(app) yet.", locale: locale,
                comment: "Headline of an app’s ratings when the store gives no rating yet. The placeholder is the app’s name. Put the word for “rated” between the double asterisks, which are not shown."
            ))
        case .collecting(let since):
            let date = day(since, now: now)
            return String(localized: LocalizedStringResource(
                "Cumulus has tracked the rating **since \(date)**.", locale: locale,
                comment: "Headline of an app’s ratings while Cumulus has fewer than a week of daily samples. The placeholder is a date such as “Nov 18”. Put the words for “since” and the date between the double asterisks, which are not shown."
            ))
        case .rose(let version):
            let name = plain(version)
            return String(localized: LocalizedStringResource(
                "The rating has **gone up** since version \(name).", locale: locale,
                comment: "Headline of an app’s ratings when the average rose after a version came out. The placeholder is the version, such as “1.4”. Put the words for “gone up” between the double asterisks, which are not shown."
            ))
        case .fell(let version):
            let name = plain(version)
            return String(localized: LocalizedStringResource(
                "The rating **dropped** after version \(name).", locale: locale,
                comment: "Headline of an app’s ratings when the average fell after a version came out. The placeholder is the version, such as “1.3.1”. Put the word for “dropped” between the double asterisks, which are not shown."
            ))
        case .steady:
            return String(localized: LocalizedStringResource(
                "The rating is **steady**.", locale: locale,
                comment: "Headline of an app’s ratings when the average has hardly moved. Put the word for “steady” between the double asterisks, which are not shown."
            ))
        case .roseSince(let since):
            let date = day(since, now: now)
            return String(localized: LocalizedStringResource(
                "The rating has **gone up** since \(date).", locale: locale,
                comment: "Headline of an app’s ratings when the average rose since Cumulus began taking samples, with no version to name. The placeholder is a date such as “Nov 18”. Put the words for “gone up” between the double asterisks, which are not shown."
            ))
        case .fellSince(let since):
            let date = day(since, now: now)
            return String(localized: LocalizedStringResource(
                "The rating has **dropped** since \(date).", locale: locale,
                comment: "Headline of an app’s ratings when the average fell since Cumulus began taking samples, with no version to name. The placeholder is a date such as “Nov 18”. Put the word for “dropped” between the double asterisks, which are not shown."
            ))
        }
    }

    func sourceLine(since: Date, now: Date) -> String {
        let date = day(since, now: now)
        return String(localized: LocalizedStringResource(
            "Read every day by Cumulus since \(date).", locale: locale,
            comment: "Line under an app’s rating figures: the average is not Apple’s history but Cumulus’s own daily samples. The placeholder is a date such as “Nov 18”."
        ))
    }
}
