import Foundation

extension AppStoreConnectClient {
    /// The newest versions of an app with their phased release: one request, no paging.
    func appStoreVersions(appID: String) async throws(AppStoreConnectError) -> [AppStoreVersion] {
        let page: JSONAPIDocument<AppStoreVersionAttributes> = try await document(at: AppStoreConnectEndpoint.appStoreVersions(appID: appID))
        return page.appStoreVersions
    }

    /// The recent submissions of an app to the App Review: one request, no paging.
    func reviewSubmissions(appID: String) async throws(AppStoreConnectError) -> [ReviewSubmission] {
        let page: JSONAPIDocument<ReviewSubmissionAttributes> = try await document(at: AppStoreConnectEndpoint.reviewSubmissions(appID: appID))
        return page.reviewSubmissions
    }

    /// What each item of a submission is.
    func reviewSubmissionItems(submissionID: String) async throws(AppStoreConnectError) -> [ReviewSubmissionItem] {
        let page: JSONAPIDocument<ReviewSubmissionItemAttributes> = try await document(at: AppStoreConnectEndpoint.reviewSubmissionItems(submissionID: submissionID))
        return page.reviewSubmissionItems
    }
}
