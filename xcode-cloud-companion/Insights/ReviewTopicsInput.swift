import Foundation

/// The reviews the model reads, numbered, cut to a budget. Only the reviews with words are sent: a rating alone says nothing about a topic.
nonisolated struct ReviewTopicsInput: Sendable, Equatable {
    /// The model's context is 8,192 tokens; the instructions, the answer format and the answer take about 1,500. At 2.5 characters
    /// per token, 6,000 characters are about 2,400.
    static let characterBudget = 6000
    static let maximumReviews = 60
    static let minimumReviews = 6
    static let titleLimit = 80
    static let bodyLimits = [300, 200, 140, 90]

    let text: String
    /// The review identifiers in the order shown: the model names `[0]` to `[count - 1]` and no other.
    let reviewIDs: [String]

    var shownCount: Int { reviewIDs.count }

    static func hasWords(_ review: CustomerReview) -> Bool {
        !(review.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(review.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The newest reviews with words, as many as fit; nil under six, where no topic could hold three.
    init?(reviews: [CustomerReview], characterBudget: Int = ReviewTopicsInput.characterBudget) {
        let candidates = reviews.filter(Self.hasWords)
            .sorted { ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast) }
            .prefix(Self.maximumReviews)
        var chosen: (lines: [String], ids: [String]) = ([], [])
        for limit in Self.bodyLimits {
            var lines: [String] = []
            var ids: [String] = []
            var used = 0
            for review in candidates {
                let line = Self.line(for: review, index: ids.count, bodyLimit: limit)
                guard used + line.count + 1 <= characterBudget else { break }
                used += line.count + 1
                lines.append(line)
                ids.append(review.id)
            }
            chosen = (lines, ids)
            if ids.count == candidates.count { break }
        }
        guard chosen.ids.count >= Self.minimumReviews else { return nil }
        text = chosen.lines.joined(separator: "\n")
        reviewIDs = chosen.ids
    }

    static func line(for review: CustomerReview, index: Int, bodyLimit: Int) -> String {
        var parts: [String] = []
        if let rating = review.rating { parts.append("\(rating)/5") }
        if let title = clean(review.title, limit: titleLimit), !title.isEmpty { parts.append(title) }
        if let body = clean(review.body, limit: bodyLimit), !body.isEmpty { parts.append(body) }
        return "[\(index)] " + parts.joined(separator: " | ")
    }

    private static func clean(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard flat.count > limit else { return flat }
        return String(flat.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
