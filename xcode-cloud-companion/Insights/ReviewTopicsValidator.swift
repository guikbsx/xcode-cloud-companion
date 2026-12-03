import Foundation

/// What the model grouped is checked against the reviews it was given: whatever fails a check is dropped, and fewer than two
/// topics left means none.
nonisolated enum ReviewTopicsValidator {
    static let maximumNameLength = 40
    static let minimumReviewsPerTopic = 3
    static let minimumTopics = 2
    static let maximumTopics = 6

    struct Topic: Sendable, Equatable {
        var name: String
        var reviewIndexes: [Int]
    }

    /// A name that is empty, too long or on several lines drops its topic; an index out of range or taken by an earlier topic drops
    /// that index; a topic left with fewer than three reviews, or named like an earlier one, is dropped. The biggest topic comes first.
    static func validTopics(_ topics: [Topic], input: ReviewTopicsInput) -> [Topic]? {
        var used: Set<Int> = []
        var names: Set<String> = []
        var kept: [Topic] = []
        for topic in topics {
            let name = topic.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= maximumNameLength, !name.contains(where: \.isNewline),
                  names.insert(name.lowercased()).inserted
            else { continue }
            var seen: Set<Int> = []
            let indexes = topic.reviewIndexes.filter {
                (0..<input.shownCount).contains($0) && !used.contains($0) && seen.insert($0).inserted
            }
            guard indexes.count >= minimumReviewsPerTopic else { continue }
            used.formUnion(indexes)
            kept.append(Topic(name: name, reviewIndexes: indexes.sorted()))
        }
        let ordered = kept.enumerated().sorted { first, second in
            let (a, b) = (first.element.reviewIndexes.count, second.element.reviewIndexes.count)
            return a != b ? a > b : first.offset < second.offset
        }
        .map(\.element)
        let limited = Array(ordered.prefix(maximumTopics))
        return limited.count >= minimumTopics ? limited : nil
    }
}
