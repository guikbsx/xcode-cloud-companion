import Foundation

/// The App Store country an app's rating is read in: the region of the Mac unless the user chose another one.
nonisolated enum RatingsCountry {
    struct Choice: Equatable, Sendable, Identifiable {
        /// Alpha-2, lower case: what the lookup takes.
        let code: String
        let name: String

        var id: String { code }
    }

    static let fallback = "us"

    /// A code the lookup can take, in lower case; nil for anything else.
    static func normalized(_ code: String?) -> String? {
        guard let code = code?.lowercased(), code.count == 2, code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return code
    }

    static func defaultCode(locale: Locale) -> String {
        normalized(locale.region?.identifier) ?? fallback
    }

    /// The countries one can pick, named in the language of `locale` and sorted by that name.
    static func choices(locale: Locale) -> [Choice] {
        Locale.Region.isoRegions
            .filter { $0.subRegions.isEmpty }
            .compactMap { region -> Choice? in
                guard let code = normalized(region.identifier), let name = locale.localizedString(forRegionCode: region.identifier) else { return nil }
                return Choice(code: code, name: name)
            }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    static func name(of code: String, locale: Locale) -> String {
        locale.localizedString(forRegionCode: code.uppercased()) ?? code.uppercased()
    }
}
