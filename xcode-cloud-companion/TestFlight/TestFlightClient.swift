import Foundation

extension AppStoreConnectClient {
    /// The newest TestFlight builds of an app: one request, no paging.
    func testFlightBuilds(appID: String) async throws(AppStoreConnectError) -> [TestFlightBuild] {
        let page: JSONAPIDocument<TestFlightBuildAttributes> = try await document(at: AppStoreConnectEndpoint.testFlightBuilds(appID: appID))
        return page.testFlightBuilds
    }

    /// What the testers did with a build; nil when Apple gave no count.
    func testFlightUsage(buildID: String, at date: Date) async throws(AppStoreConnectError) -> TestFlightBuildUsage? {
        let document: TestFlightUsageDocument = try await decoded(at: AppStoreConnectEndpoint.betaBuildUsages(buildID: buildID))
        return document.usage(at: date)
    }

    /// The five latest pieces of feedback of one kind, newest first.
    func testFlightFeedback(appID: String, kind: TestFlightFeedback.Kind) async throws(AppStoreConnectError) -> [TestFlightFeedback] {
        let page: JSONAPIDocument<TestFlightFeedbackAttributes> = try await document(at: AppStoreConnectEndpoint.betaFeedback(appID: appID, kind: kind))
        return page.feedback(kind: kind)
    }
}
