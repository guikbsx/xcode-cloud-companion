import AppKit
import Foundation
import Testing
@testable import XcodeCloudCompanion

@MainActor
struct AppPageAddressTests {
    @Test func aReviewAddressNamesTheBlockItScrollsTo() throws {
        let review = try #require(CumulusURL.app(productID: "p1", section: .review))
        let reviews = try #require(CumulusURL.app(productID: "p1", section: .reviews))

        #expect(review.absoluteString == "cumulus://app/p1#review")
        #expect(CumulusURL.destination(of: review) == .appSection("p1", .review))
        #expect(CumulusURL.destination(of: reviews) == .appSection("p1", .reviews))
        #expect(CumulusURL.destination(of: try #require(CumulusURL.app(productID: "p1"))) == .app("p1"))
    }

    @Test(arguments: ["cumulus://app/p1#other", "cumulus://app/p1#", "cumulus://app/p1#REVIEW", "cumulus://app/p1#review/x"])
    func anUnknownBlockLeavesThePageAtItsTop(address: String) throws {
        #expect(CumulusURL.destination(of: try #require(URL(string: address))) == .app("p1"))
    }

    @Test func aBlockAddressStillNeedsAValidProduct() throws {
        #expect(CumulusURL.app(productID: "../x", section: .review) == nil)
        #expect(CumulusURL.destination(of: try #require(URL(string: "cumulus://app/a/b#review"))) == nil)
        #expect(CumulusURL.destination(of: try #require(URL(string: "cumulus://builds#review"))) == .builds)
    }

    @Test func openingItPicksTheAppAndAsksForTheBlockOnce() throws {
        let navigation = NavigationModel()
        #expect(navigation.open(try #require(CumulusURL.app(productID: "p1", section: .reviews))))

        #expect(navigation.sidebarSelection == .product("p1"))
        let request = try #require(navigation.appPage.request)
        #expect(request.productID == "p1" && request.section == .reviews)
        #expect(AppPageSection.reviews.anchor == ReviewsBlockModel.blockID)
        #expect(AppPageSection.review.anchor == AppBallView.blockID)

        navigation.appPage.finish(DetailScrollTarget(id: request.section.anchor, serial: request.serial))
        #expect(navigation.appPage.request == nil)
    }

    @Test func aPlainAppAddressAsksForNoBlock() throws {
        let navigation = NavigationModel()
        #expect(navigation.open(try #require(CumulusURL.app(productID: "p1"))))
        #expect(navigation.appPage.request == nil)
    }

    @Test func aNewRequestIsNotTakenForTheOneThatWasAnswered() throws {
        let page = AppPageState()
        page.show(.review, ofProduct: "p1")
        let first = try #require(page.request)
        page.show(.review, ofProduct: "p1")
        page.finish(DetailScrollTarget(id: first.section.anchor, serial: first.serial))
        #expect(page.request != nil, "the first answer does not clear the second request")
    }
}

struct AppStorePillTests {
    private let now = Date(timeIntervalSince1970: 1_795_125_600)

    @Test func itNamesTheNewestVersionThatIsMovingThroughTheReview() {
        #expect(AppStorePill.text(reading: AppBallDemo.reading(.calm, now: now)) == "App Store: 1.4 in review")
        #expect(AppStorePill.text(reading: AppBallDemo.reading(.busy, now: now)) == "App Store: 1.4 approved")
    }

    @Test func aVersionThatIsLiveOrAnApplessReadingSaysNothing() {
        var reading = AppBallDemo.reading(.calm, now: now)
        reading.versions = reading.versions.filter { AppStoreReviewPhase.of($0, submissions: reading.submissions) == .live }
        #expect(AppStorePill.text(reading: reading) == nil)
        #expect(AppStorePill.text(reading: nil) == nil)
    }

    @Test(arguments: [(AppStoreReviewPhase.waiting, "App Store: 1.4 waiting for review"), (.rejected, "App Store: 1.4 rejected")])
    func eachStepHasItsWords(phase: AppStoreReviewPhase, expected: String) {
        #expect(AppStorePill.text(phase, version: "1.4") == expected)
        #expect(AppStorePill.text(.live, version: "1.4") == nil)
    }
}

@MainActor
struct AppPageReviewTests {
    private func session() async throws -> AccountSession {
        try await TestAccounts().add("Personal")
    }

    @Test func anAppWithoutAnAppIDKeepsTheOldPage() async throws {
        let product = CIProduct(id: "p9", name: "lib", productType: "FRAMEWORK", appID: nil, appName: nil, bundleID: nil)

        let page = AppPageReview.make(product: product, session: try await session(), teamID: nil, now: Date())

        #expect(page.isEmpty && page.pill == nil)
    }

    @Test func anAppNothingWasReadFromKeepsTheOldPage() async throws {
        let product = CIProduct(id: "p1", name: "elan", productType: "APP", appID: "1", appName: "Elan", bundleID: nil)

        let page = AppPageReview.make(product: product, session: try await session(), teamID: nil, now: Date())

        #expect(page.isEmpty, "no block, no heading, no room kept for them")
        #expect(!page.showsBall && page.history == nil && page.reviews == nil)
    }

    @Test func aRatingThatIsNotOnTheStoreOfTheCountryShowsNoBlock() {
        let facts = ReviewsBlockDemo.facts(.empty, now: Date(timeIntervalSince1970: 1_795_125_600))
        #expect(AppPageReview.isShown(facts, availability: .available))
        #expect(!AppPageReview.isShown(facts, availability: .notInStore))
        var bare = facts
        bare.samples = []
        bare.reviews = []
        #expect(!AppPageReview.isShown(bare, availability: .unknown))
    }
}

/// The page in the real window: what it reads, what it asks, where it scrolls.
@MainActor
@Suite(.serialized)
struct AppPageWindowTests {
    @Test func openingThePageAsksAppleForNothingOfTheAppStore() async throws {
        let rig = try await AppPageRig.make()
        let window = try await rig.open(width: 1500, height: 900, dark: false)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))

        let paths = await rig.transport.requests.compactMap(\.url).map(\.absoluteString)
        for read in ["appStoreVersions", "reviewSubmissions", "customerReviews", "customerReviewSummarizations", "itunes.apple.com", "betaBuildUsages"] {
            #expect(!paths.contains { $0.contains(read) }, "opening the page asked for \(read)")
        }
    }

    @Test func aReviewAddressScrollsThePageToItsBlock() async throws {
        let rig = try await AppPageRig.make(ball: .busy, reviews: .topics)
        let window = try await rig.open(width: 1500, height: 700, dark: false)
        defer { window.close() }
        let scroll = try #require(AppPageRig.pageScrollView(in: window))
        let top = scroll.contentView.bounds.origin.y

        #expect(rig.navigation.open(try #require(CumulusURL.app(productID: AppPageRig.productID, section: .reviews))))
        try await Task.sleep(for: .milliseconds(900))

        #expect(scroll.contentView.bounds.origin.y > top + 100, "the page stayed at its top")
        #expect(rig.navigation.appPage.request == nil, "the request was answered")
    }

    @Test func theLineToWatchPointsAtATopicOfThePage() async throws {
        let rig = try await AppPageRig.make(ball: .busy, reviews: .topics)
        let window = try await rig.open(width: 1500, height: 700, dark: false)
        defer { window.close() }

        let product = try #require(rig.session.buildStore.snapshot.products.first)
        let model = AppPageReview.make(product: product, session: rig.session, teamID: nil, now: Date())
        let line = try #require(model.ball.watchLine)
        #expect(line.id == ReviewsBlockModel.scrollID(forTopic: "iCloud sync"))
    }
}
