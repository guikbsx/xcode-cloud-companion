import Foundation
import FoundationModels
import OSLog

nonisolated protocol ReviewTopicsGenerating: Sendable {
    func generate(for input: ReviewTopicsInput, language: FailureInsightLanguage) async throws -> [ReviewTopicsValidator.Topic]
}

@available(macOS 26, *)
@Generable
nonisolated struct ModelReviewTopic {
    @Guide(description: "Short name of what these reviews talk about")
    var name: String
    @Guide(description: "The [n] indexes of the reviews about this topic")
    var reviewIndexes: [Int]
}

@available(macOS 26, *)
@Generable
nonisolated struct ModelReviewTopics {
    @Guide(description: "At most six topics; each review is in at most one topic")
    var topics: [ModelReviewTopic]
}

/// Refuses every request, for the places where the real model must never be asked (tests).
nonisolated struct UnavailableReviewTopicsGenerator: ReviewTopicsGenerating {
    func generate(for input: ReviewTopicsInput, language: FailureInsightLanguage) async throws -> [ReviewTopicsValidator.Topic] {
        throw FailureInsightError.unavailable("not asked")
    }
}

/// The instructions are prompts, not interface: the model answers in French only when they are written in French.
nonisolated enum ReviewTopicsPrompts {
    static func instructions(language: FailureInsightLanguage) -> String {
        switch language {
        case .english:
            """
            You read the written reviews of an app, numbered [n], and group them by what they talk about. Use only what the reviews say: never invent a topic nobody wrote about.
            Give at most 6 topics. Each topic has a name of at most 40 characters, in English, such as a feature, a device or a kind of problem, and the [n] indexes of its reviews. \
            A review is in at most one topic. A topic holds at least 3 reviews. Leave out reviews that fit no topic. Give two topics or more, or none. Do not judge, do not advise, do not summarize.
            """
        case .french:
            """
            Tu lis les avis écrits d'une app, numérotés [n], et tu les regroupes selon ce dont ils parlent. Appuie-toi uniquement sur ce que disent les avis : n'invente aucun sujet dont personne n'a parlé. Réponds toujours en français.
            Donne 6 sujets au plus. Chaque sujet a un nom en français de 40 caractères au plus, comme une fonction, un appareil ou un type de problème, et les index [n] de ses avis. \
            Un avis est dans un seul sujet. Un sujet réunit au moins 3 avis. Laisse de côté les avis qui n'entrent dans aucun sujet. Donne au moins deux sujets, ou aucun. Ne juge pas, ne conseille pas, ne résume pas.
            """
        }
    }

    static func request(for input: ReviewTopicsInput, language: FailureInsightLanguage) -> String {
        (language == .french ? "Avis :\n\n" : "Reviews:\n\n") + input.text
    }
}

/// The on-device model, with a fresh session for every request: nothing from one app leaks into the next.
@available(macOS 26, *)
nonisolated struct FoundationModelsReviewTopicsGenerator: ReviewTopicsGenerating {
    static let answerTokens = 700

    func generate(for input: ReviewTopicsInput, language: FailureInsightLanguage) async throws -> [ReviewTopicsValidator.Topic] {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
            throw FailureInsightError.unavailable(String(describing: model.availability))
        }
        guard model.supportsLocale(language.locale) else { throw FailureInsightError.unavailable("language not supported") }
        let session = LanguageModelSession(instructions: ReviewTopicsPrompts.instructions(language: language))
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: Self.answerTokens)
        let answer = try await session.respond(to: ReviewTopicsPrompts.request(for: input, language: language), generating: ModelReviewTopics.self, options: options).content
        return answer.topics.map { ReviewTopicsValidator.Topic(name: $0.name, reviewIndexes: $0.reviewIndexes) }
    }
}

/// Groups an app's reviews by topic, one app at a time. Anything that goes wrong is "no topics", with the reason in the log.
actor ReviewTopicsService {
    struct Outcome: Sendable, Equatable {
        /// The reviews the model was shown, in order: what a later arrival is compared with.
        var shownReviewIDs: [String]
        /// Nil when the model gave nothing usable; the identifiers are those of the reviews of each topic.
        var topics: [ReviewTopicsRecord.Topic]?
    }

    private static let logger = Logger(subsystem: "com.guik.xcode-cloud-companion", category: "reviewTopics")

    private let generator: any ReviewTopicsGenerating
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(generator: (any ReviewTopicsGenerating)? = nil) {
        if let generator {
            self.generator = generator
        } else if #available(macOS 26, *) {
            self.generator = FoundationModelsReviewTopicsGenerator()
        } else {
            self.generator = UnavailableReviewTopicsGenerator()
        }
    }

    /// Nil when nothing was asked (too few reviews with words) or when the model could not answer: nothing is kept then.
    func topics(for reviews: [CustomerReview], language: FailureInsightLanguage) async -> Outcome? {
        guard let input = ReviewTopicsInput(reviews: reviews) else { return nil }
        await acquire()
        defer { release() }
        do {
            let raw = try await generator.generate(for: input, language: language)
            let valid = ReviewTopicsValidator.validTopics(raw, input: input)
            if valid == nil { Self.logger.info("Topics rejected: \(raw.count) topic(s) given, fewer than two valid") }
            let topics = valid?.map { topic in
                ReviewTopicsRecord.Topic(name: topic.name, reviewIDs: topic.reviewIndexes.map { input.reviewIDs[$0] })
            }
            return Outcome(shownReviewIDs: input.reviewIDs, topics: topics)
        } catch {
            Self.logger.info("No topics: \(Self.reason(error), privacy: .public)")
            return nil
        }
    }

    private func acquire() async {
        guard isBusy else {
            isBusy = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func release() {
        if waiting.isEmpty {
            isBusy = false
        } else {
            waiting.removeFirst().resume()
        }
    }

    private static func reason(_ error: any Error) -> String {
        if case .unavailable(let reason)? = error as? FailureInsightError { return reason }
        let description = String(describing: error)
        return String(description.split(separator: "(").first ?? "error")
    }
}
