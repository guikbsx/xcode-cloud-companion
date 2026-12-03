import Foundation

/// What the top of an app's page says about the App Store: who has the ball, how the reviews went, what people say. Each block is
/// there only when there is something to say; an app with nothing to ask the App Store about keeps the page it always had.
struct AppPageReview {
    var pill: String?
    var ball: AppBallModel
    var history: ReviewHistoryModel?
    var reviews: ReviewsBlockModel?
    var countries: [RatingsCountry.Choice] = []
    var country = ""
    var countryName = ""
    /// The app's distribution page in App Store Connect.
    var connectURL: URL?

    static let none = AppPageReview(
        pill: nil, ball: AppBallModel.make(reading: nil, isReading: false, isForbidden: false, now: Date(timeIntervalSince1970: 0)), history: nil, reviews: nil
    )

    var showsBall: Bool { ball.content != .hidden }
    /// Whether none of the blocks is on the page: the subheading of Xcode Cloud and TestFlight only follows one.
    var isEmpty: Bool { !showsBall && history == nil && reviews == nil }

    /// Reads what the stores hold in memory and nothing else: no request, no disk.
    @MainActor
    static func make(
        product: CIProduct, session: AccountSession, teamID: String?, now: Date, calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent
    ) -> AppPageReview {
        let store = session.appStore
        var appID = product.appID
        #if DEBUG
        if appID == nil, store.demoMode != nil || store.reviewsDemoMode != nil { appID = "demo" }
        #endif
        guard let appID else { return .none }

        let reading = store.reading(for: product.id)
        let isForbidden = store.isForbidden
        let ratings = session.ratings
        var facts = reviewsFacts(appID: appID, name: product.displayName, session: session, now: now, calendar: calendar, locale: locale)
        #if DEBUG
        if let mode = store.reviewsDemoMode {
            facts = ReviewsBlockDemo.facts(mode, now: now, calendar: calendar, locale: locale)
        }
        #endif

        let reviews = isShown(facts, availability: ratings.availability(forAppID: appID)) ? ReviewsBlockModel.make(facts) : nil
        let ball = AppBallModel.make(
            reading: reading, isReading: store.isReading(product.id), isForbidden: isForbidden, watch: reviews?.watch, now: now, locale: locale, calendar: calendar
        )
        return AppPageReview(
            pill: AppStorePill.text(reading: reading), ball: ball,
            history: ReviewHistoryModel.make(reading: reading, isForbidden: isForbidden, now: now, locale: locale, calendar: calendar),
            reviews: reviews, countries: ratings.countryChoices, country: facts.country, countryName: facts.countryName,
            connectURL: AppStoreConnectLinks.distribution(appID: appID, teamID: teamID)
        )
    }

    /// A rating Cumulus has noted or a review it has read; an app that is not on the Store of its country has neither.
    static func isShown(_ facts: ReviewsBlockModel.Facts, availability: AppRatingsStore.Availability) -> Bool {
        availability != .notInStore && (!facts.samples.isEmpty || !facts.reviews.isEmpty)
    }

    @MainActor
    private static func reviewsFacts(appID: String, name: String, session: AccountSession, now: Date, calendar: Calendar, locale: Locale) -> ReviewsBlockModel.Facts {
        let ratings = session.ratings
        return ReviewsBlockModel.Facts(
            headline: ratings.headline(forAppID: appID, appName: name), samples: ratings.samples(forAppID: appID), effects: ratings.effects(forAppID: appID),
            reviews: ratings.reviews(forAppID: appID), summary: ratings.summary(forAppID: appID),
            country: ratings.country(forAppID: appID), countryName: ratings.countryName(forAppID: appID),
            record: session.reviewTopics.record(forAppID: appID), isAIOpen: session.reviewTopics.isOpen(),
            isGenerating: session.reviewTopics.isGenerating(appID), isReadingReviews: ratings.isReading(appID),
            sourceLine: ratings.sourceLine(forAppID: appID), now: now, calendar: calendar, locale: locale
        )
    }
}
