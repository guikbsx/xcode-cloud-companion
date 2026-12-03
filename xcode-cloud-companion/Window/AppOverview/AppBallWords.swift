import Foundation

/// Every sentence of the “who has the ball” block at the top of an app's page. A sentence is one catalog entry; the part of a
/// title to put forward is wrapped in `**`. Times come formatted for `locale`, in the time zone of `calendar`, the day being told
/// from `now`.
nonisolated struct AppBallWords: Sendable {
    var locale: Locale = .autoupdatingCurrent
    var calendar: Calendar = .current
    var now: Date = Date()

    // MARK: Figures

    func time(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.locale = locale
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    func day(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.locale = locale
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// “18:40” today, “yesterday 18:40”, then “14 Nov 18:40”.
    func moment(_ date: Date) -> String {
        let clock = time(date)
        if calendar.isDate(date, inSameDayAs: now) { return clock }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: LocalizedStringResource("yesterday \(clock)", locale: locale, comment: "A time of yesterday, such as “yesterday 18:40”. The placeholder is a time."))
        }
        return "\(day(date)) \(clock)"
    }

    func duration(_ seconds: TimeInterval) -> String {
        UsageFormat.minutes(max(60, seconds) / 60, locale: locale)
    }

    func percent(_ fraction: Double) -> String {
        UsageFormat.percent(fraction, locale: locale)
    }

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
    }

    // MARK: Titles

    func youHaveThings(_ count: Int) -> String {
        String(localized: LocalizedStringResource(
            "**\(count) things** need you.", locale: locale,
            comment: "Title of an app's page when things wait for the developer. The placeholder is a number. Put the number and the word for “things” between the double asterisks, which are not shown. “1 thing needs you.”"
        ))
    }

    func appleHasThings(_ count: Int) -> String {
        String(localized: LocalizedStringResource(
            "Nothing is waiting for you. Apple has **\(count) things** in hand.", locale: locale,
            comment: "Title of an app's page when nothing waits for the developer and Apple holds some things (reviews, a phased release). The placeholder is a number. Put the number and the word for “things” between the double asterisks, which are not shown."
        ))
    }

    var nothingAnywhere: String {
        String(localized: LocalizedStringResource(
            "Nothing is waiting for you or at Apple.", locale: locale,
            comment: "Title of an app's page when no version is moving through the App Store and nothing waits for the developer"
        ))
    }

    // MARK: Chez Apple

    func waiting(_ version: String) -> String {
        String(localized: LocalizedStringResource("\(plain(version)) is waiting for review.", locale: locale, comment: "A version submitted to App Review that has not started. The placeholder is a version such as “1.4 (412)”."))
    }

    func inReview(_ version: String) -> String {
        String(localized: LocalizedStringResource("\(plain(version)) is in review.", locale: locale, comment: "A version being reviewed by Apple. The placeholder is a version such as “1.4 (412)”."))
    }

    func processing(_ version: String) -> String {
        String(localized: LocalizedStringResource("\(plain(version)) is being processed for the App Store.", locale: locale, comment: "A version approved by Apple and on its way to the App Store. The placeholder is a version such as “1.4 (412)”."))
    }

    func eventWaiting(_ name: String) -> String {
        String(localized: LocalizedStringResource("In-app event “\(plain(name))” is waiting for review.", locale: locale, comment: "An in-app event submitted to App Review. The placeholder is the event's name."))
    }

    var pageWaiting: String {
        String(localized: LocalizedStringResource("A custom product page is waiting for review.", locale: locale, comment: "A custom product page submitted to App Review"))
    }

    var experimentWaiting: String {
        String(localized: LocalizedStringResource("A product page test is waiting for review.", locale: locale, comment: "A product page optimization test submitted to App Review"))
    }

    func othersWaiting(_ count: Int) -> String {
        String(localized: LocalizedStringResource("\(count) other items are waiting for review.", locale: locale, comment: "Items of a submission that Cumulus cannot name, such as in-app purchases, waiting for App Review. The placeholder is a number."))
    }

    func phased(_ version: String, reaching fraction: Double) -> String {
        let share = percent(fraction)
        return String(localized: LocalizedStringResource("\(plain(version)) is reaching \(share) of users.", locale: locale, comment: "A phased release in progress. The first placeholder is a version such as “1.3.2”, the second a percentage such as “20%”."))
    }

    func phasedUnderWay(_ version: String) -> String {
        String(localized: LocalizedStringResource("The \(plain(version)) phased release is under way.", locale: locale, comment: "A phased release in progress whose day is not known. The placeholder is a version such as “1.3.2”."))
    }

    func phasedPaused(_ version: String) -> String {
        String(localized: LocalizedStringResource("The \(plain(version)) phased release is paused.", locale: locale, comment: "A phased release that was paused. The placeholder is a version such as “1.3.2”."))
    }

    // MARK: À toi

    func rejected(_ version: String) -> String {
        String(localized: LocalizedStringResource("\(plain(version)) was rejected.", locale: locale, comment: "A version refused by App Review. The placeholder is a version such as “1.3.1”."))
    }

    func ready(_ version: String) -> String {
        String(localized: LocalizedStringResource("\(plain(version)) is ready to publish.", locale: locale, comment: "A version approved by Apple that waits for the developer to release it. The placeholder is a version such as “1.4”."))
    }

    func notSent(_ version: String) -> String {
        String(localized: LocalizedStringResource("\(plain(version)) has not been sent for review yet.", locale: locale, comment: "A version in preparation that already has a build. The placeholder is a version such as “1.5”."))
    }

    var nothingToDo: String {
        String(localized: LocalizedStringResource("Nothing to do.", locale: locale, comment: "In the “For you” column of an app's page when nothing waits for the developer"))
    }

    func nextForYou(_ version: String) -> String {
        String(localized: LocalizedStringResource("The next thing for you: publish \(plain(version)), it is set to manual release.", locale: locale, comment: "Under “Nothing to do.”: the next thing the developer will have to do. The placeholder is a version such as “1.4”."))
    }

    var nothingAtApple: String {
        String(localized: LocalizedStringResource("Nothing is in Apple’s hands.", locale: locale, comment: "In the “At Apple” column of an app's page when nothing is being reviewed or rolled out"))
    }

    func more(_ count: Int) -> String {
        String(localized: LocalizedStringResource("and \(count) more", locale: locale, comment: "Under a column of an app's page that lists five things: the others, not listed. “and 2 more”"))
    }

    // MARK: Proofs

    func sent(_ date: Date) -> String {
        let moment = moment(date)
        return String(localized: LocalizedStringResource("Sent \(moment).", locale: locale, comment: "When a version was sent to App Review, from Apple's own date. The placeholder is a time such as “yesterday 18:40”."))
    }

    func submitted(_ date: Date) -> String {
        let moment = moment(date)
        return String(localized: LocalizedStringResource("Submitted \(moment).", locale: locale, comment: "When an item (an event, a product page) was sent to App Review, from Apple's own date. The placeholder is a time such as “yesterday 18:40”."))
    }

    func sentWith(_ version: String) -> String {
        String(localized: LocalizedStringResource("Sent with \(plain(version)).", locale: locale, comment: "An item was sent to App Review in the same submission as a version. The placeholder is a version such as “1.4”."))
    }

    func sentInReview(sent: Date, since: Date) -> String {
        let sentMoment = moment(sent)
        let sinceMoment = moment(since)
        return String(localized: LocalizedStringResource("Sent \(sentMoment), in review since \(sinceMoment) (seen by Cumulus).", locale: locale, comment: "Proof under a version in review: Apple's send date, then the time at which Cumulus saw the review start. The placeholders are times such as “yesterday 18:40” and “09:05”."))
    }

    func inReviewSince(_ date: Date) -> String {
        let moment = moment(date)
        return String(localized: LocalizedStringResource("In review since \(moment) (seen by Cumulus).", locale: locale, comment: "Proof under a version in review: the time at which Cumulus saw the review start."))
    }

    func waitingSince(_ date: Date) -> String {
        let moment = moment(date)
        return String(localized: LocalizedStringResource("Waiting since \(moment) (seen by Cumulus).", locale: locale, comment: "Proof under a version that waits for review: the time at which Cumulus saw it waiting."))
    }

    func approved(_ date: Date) -> String {
        let moment = moment(date)
        return String(localized: LocalizedStringResource("Approved \(moment) (seen by Cumulus).", locale: locale, comment: "Proof under an approved version: the time at which Cumulus saw it approved. The placeholder is a time such as “yesterday 16:20”."))
    }

    func rejectedAt(_ date: Date) -> String {
        let moment = moment(date)
        return String(localized: LocalizedStringResource("Rejected \(moment) (seen by Cumulus).", locale: locale, comment: "Proof under a refused version: the time at which Cumulus saw the refusal. The placeholder is a time such as “yesterday 10:12”."))
    }

    func buildAttached(_ build: String) -> String {
        String(localized: LocalizedStringResource("Build \(build) is attached.", locale: locale, comment: "Proof under a version in preparation: the number of the build it already has."))
    }

    func phasedProof(day: Int, start: Date?) -> String {
        guard let start else {
            return String(localized: LocalizedStringResource("Phased release, day \(day) of 7.", locale: locale, comment: "Proof under a phased release: the day it is at, out of seven."))
        }
        let started = self.day(start)
        return String(localized: LocalizedStringResource("Phased release, day \(day) of 7 · started \(started)", locale: locale, comment: "Proof under a phased release: the day it is at, out of seven, and its start date such as “Nov 14”. Keep the middle dot."))
    }

    func phasedStarted(_ start: Date) -> String {
        let started = day(start)
        return String(localized: LocalizedStringResource("Phased release started \(started).", locale: locale, comment: "Proof under a phased release whose day is not known: its start date such as “Nov 14”."))
    }

    func pausedProof(day: Int, fraction: Double, start: Date?) -> String {
        let share = percent(fraction)
        guard let start else {
            return String(localized: LocalizedStringResource("Paused at day \(day) of 7 (\(share)).", locale: locale, comment: "Proof under a paused phased release: the day it stopped at, and the share of users it reached."))
        }
        let started = self.day(start)
        return String(localized: LocalizedStringResource("Paused at day \(day) of 7 (\(share)) · started \(started)", locale: locale, comment: "Proof under a paused phased release: the day it stopped at, the share of users it reached and its start date such as “Nov 14”. Keep the middle dot."))
    }

    func longerThanUsual(_ median: TimeInterval) -> String {
        let usual = duration(median)
        return String(localized: LocalizedStringResource("Longer than usual (~\(usual)).", locale: locale, comment: "Proof under something that takes longer than Apple usually does. The placeholder is the usual length, such as “1 hr, 30 min”."))
    }

    func withinTheNorm(usual: TimeInterval) -> String {
        let length = duration(usual)
        return String(localized: LocalizedStringResource("Usually ~\(length) of review; this one is within the norm.", locale: locale, comment: "Under a version in review: the usual length of a review, and that this one is not longer. The placeholder is a length such as “1 hr, 30 min”."))
    }

    func runningLonger(usual: TimeInterval, ratio: Double) -> String {
        let length = duration(usual)
        let factor = ratio.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        return String(localized: LocalizedStringResource("Usually ~\(length) of review; this one has already run \(factor)× longer.", locale: locale, comment: "Under a version in review: the usual length of a review, and how many times longer this one already is. The second placeholder is a number such as “2”."))
    }

    // MARK: Times on the right

    func end(_ date: Date) -> String {
        let clock = time(date)
        return String(localized: LocalizedStringResource("end ~\(clock)", locale: locale, comment: "Probable end of a wait or a review, at the right of a line. The placeholder is a time such as “11:30”. Keep the tilde."))
    }

    func elapsed(_ seconds: TimeInterval) -> String {
        let length = duration(seconds)
        return String(localized: LocalizedStringResource("for \(length)", locale: locale, comment: "How long a wait or a review has lasted, at the right of a line. The placeholder is a length such as “2 hr, 14 min”."))
    }

    func spokenEnd(_ date: Date) -> String {
        let clock = time(date)
        return String(localized: LocalizedStringResource("Estimated end around \(clock).", locale: locale, comment: "Said by VoiceOver for the probable end of a wait or a review. The placeholder is a time such as “11:30”."))
    }

    func spokenElapsed(_ seconds: TimeInterval) -> String {
        let length = duration(seconds)
        return String(localized: LocalizedStringResource("For \(length) so far.", locale: locale, comment: "Said by VoiceOver for how long a wait or a review has lasted. The placeholder is a length such as “2 hr, 14 min”."))
    }

    func phasedEnd(fraction: Double, on date: Date) -> String {
        let share = percent(fraction)
        let when = day(date)
        return String(localized: LocalizedStringResource("\(share) by \(when)", locale: locale, comment: "When a phased release reaches everyone, at the right of a line. The placeholders are “100%” and a date such as “Nov 21”."))
    }

    func reviewsCaption(count: Int, elapsed seconds: TimeInterval) -> String {
        let length = unbroken(duration(seconds))
        return String(localized: LocalizedStringResource("your last \(count) reviews · here for \(length)", locale: locale, comment: "Under the bar of the usual length of a review: how many past reviews it rests on, and how long this one has lasted. Keep the middle dot."))
    }

    func waitsCaption(count: Int, elapsed seconds: TimeInterval) -> String {
        let length = unbroken(duration(seconds))
        return String(localized: LocalizedStringResource("your last \(count) waits · here for \(length)", locale: locale, comment: "Under the bar of the usual wait before a review: how many past waits it rests on, and how long this one has lasted. Keep the middle dot."))
    }

    /// A length that a narrow caption wraps around, never through: “3 hr, 40 min” stays on one line.
    private func unbroken(_ text: String) -> String {
        text.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    // MARK: À surveiller

    func watch(topic: String, reviews: Int, rating: Double) -> String {
        let count = String(localized: LocalizedStringResource("\(reviews) reviews", locale: locale, comment: "A number of written reviews, such as “7 reviews”"))
        let stars = rating.formatted(.number.precision(.fractionLength(1)).locale(locale))
        return String(localized: LocalizedStringResource(
            "Worth watching: a new topic in the reviews, “\(plain(topic))” (\(count), \(stars) out of 5 on average).", locale: locale,
            comment: "Under the two columns of an app's page: a topic that appeared in the reviews since the last version and is rated low. The placeholders are the topic, a number of reviews such as “7 reviews” and an average rating such as “2.4”."
        ))
    }

    var source: String {
        String(localized: LocalizedStringResource(
            "Times noted by Cumulus when it sees a state change · Apple only dates the submission · forecasts from your last \(AppStoreReviewTimes.sampleSize) reviews.", locale: locale,
            comment: "Grey note under the two columns of an app's page. Keep the middle dots. The placeholder is a number of reviews."
        ))
    }
}
