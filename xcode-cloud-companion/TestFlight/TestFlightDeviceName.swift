import Foundation

/// A device as a tester reads it: Apple gives an identifier such as `iPhone18_1`, not a name.
nonisolated enum TestFlightDeviceName {
    private static let iPhones: [String: String] = [
        "14_7": "iPhone 14", "14_8": "iPhone 14 Plus", "15_2": "iPhone 14 Pro", "15_3": "iPhone 14 Pro Max",
        "15_4": "iPhone 15", "15_5": "iPhone 15 Plus", "16_1": "iPhone 15 Pro", "16_2": "iPhone 15 Pro Max",
        "17_1": "iPhone 16 Pro", "17_2": "iPhone 16 Pro Max", "17_3": "iPhone 16", "17_4": "iPhone 16 Plus", "17_5": "iPhone 16e",
        "18_1": "iPhone 17 Pro", "18_2": "iPhone 17 Pro Max", "18_3": "iPhone 17", "18_4": "iPhone Air",
    ]

    /// The name of a common recent device; any other identifier comes back as it is.
    static func name(for identifier: String) -> String {
        let normalized = identifier.replacingOccurrences(of: ",", with: "_")
        if normalized.hasPrefix("iPhone"), let name = iPhones[String(normalized.dropFirst("iPhone".count))] { return name }
        if normalized.hasPrefix("iPad"), normalized.dropFirst(4).first?.isNumber == true { return "iPad" }
        if normalized.hasPrefix("Mac"), normalized.dropFirst(3).first?.isNumber == true { return "Mac" }
        return identifier
    }

    /// The system a device runs, to put before the version Apple gives (`27.2`); nil when the device is not one this knows.
    static func systemName(for identifier: String) -> String? {
        if identifier.hasPrefix("iPhone") || identifier.hasPrefix("iPad") { return "iOS" }
        if identifier.hasPrefix("Mac") { return "macOS" }
        return nil
    }
}
