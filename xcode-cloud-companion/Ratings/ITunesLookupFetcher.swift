import Foundation

/// Where the lookup comes from; tests stand in for it.
nonisolated protocol ITunesLookupFetching: Sendable {
    func lookup(appID: String, country: String) async throws -> Data
}

nonisolated enum ITunesLookupError: Error {
    case badRequest
    case badResponse
}

/// A bare `GET` on the public lookup: the app's public identifier and the country, and no header of ours, no cookie, no cache,
/// nothing of the user's.
nonisolated struct URLSessionITunesLookupFetcher: ITunesLookupFetching {
    static let sizeLimit = 1_000_000

    /// Digits for the app, two letters for the country: anything else would put something else in the address.
    static func address(appID: String, country: String) -> URL? {
        guard !appID.isEmpty, appID.allSatisfy(\.isASCII), appID.allSatisfy(\.isNumber),
              country.count == 2, country.allSatisfy({ $0.isASCII && $0.isLetter })
        else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "itunes.apple.com"
        components.path = "/lookup"
        components.queryItems = [URLQueryItem(name: "id", value: appID), URLQueryItem(name: "country", value: country.lowercased())]
        return components.url
    }

    static func request(appID: String, country: String) -> URLRequest? {
        guard let url = address(appID: appID, country: country) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 20
        return request
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }

    @concurrent func lookup(appID: String, country: String) async throws -> Data {
        guard let request = Self.request(appID: appID, country: country) else { throw ITunesLookupError.badRequest }
        let (data, response) = try await Self.makeSession().data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= Self.sizeLimit else { throw ITunesLookupError.badResponse }
        return data
    }
}
