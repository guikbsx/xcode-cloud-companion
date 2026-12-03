import SwiftUI

/// What the reviews say: the headline that explains the rating, a pill for each version followed, the topics of the reviews with
/// one open at a time, and Apple's own summary. No card, no curve: the rating has no history at Apple, and the pills say what each
/// version did to it.
struct ReviewsBlockView: View {
    static let wideWidth: CGFloat = 560

    let model: ReviewsBlockModel
    var countries: [RatingsCountry.Choice] = []
    var country: String = ""
    var countryName: String = ""
    var chooseCountry: (String) -> Void = { _ in }
    /// The app's page in App Store Connect, where a review is answered.
    var connectURL: URL?
    var initiallyOpen: String?
    @State private var open: String?
    @State private var width: CGFloat = 0

    private var isWide: Bool { width >= Self.wideWidth }
    private var words: ReviewsBlockWords { ReviewsBlockWords() }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleView
            if let subtitle = model.subtitle {
                Text(subtitle)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            pillsRow
                .padding(.top, 20)
            if let source = model.source {
                Text(source)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            content
                .padding(.top, 28)
            if let summary = model.summary {
                summaryView(summary)
                    .padding(.top, 28)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .id(ReviewsBlockModel.blockID)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear { open = open ?? initiallyOpen }
    }

    // MARK: Title

    private var titleView: some View {
        Text(attributedTitle)
            .font(.system(size: 30, weight: .bold, design: .rounded))
            .tracking(-0.3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilitySortPriority(10)
    }

    private var attributedTitle: AttributedString {
        var text = AttributedString()
        for part in model.title {
            var piece = AttributedString(part.text)
            if part.isEmphasized, model.tone != .neutral { piece.foregroundColor = OverviewColors.ink(model.tone) }
            text += piece
        }
        return text
    }

    // MARK: Pills

    private var pillsRow: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        return layout {
            if !model.pills.isEmpty {
                ReviewPillsFlow(spacing: 10, lineSpacing: 12) {
                    ForEach(model.pills) { PillView(pill: $0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if isWide {
                Spacer(minLength: 0)
            }
            if model.figure != nil || !countryName.isEmpty { countryMenu }
        }
    }

    private var countryMenu: some View {
        Menu {
            Picker("Country", selection: Binding(get: { country }, set: { chooseCountry($0) })) {
                ForEach(countries) { Text($0.name).tag($0.code) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text([model.figure, countryName].compactMap { $0 }.joined(separator: " · "))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).accessibilityHidden(true)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(OverviewColors.rule))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text("Country of the rating"))
        .accessibilityValue(Text([model.figure, countryName].compactMap { $0 }.joined(separator: ", ")))
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch model.content {
        case .none:
            EmptyView()
        case .empty(let text):
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        case .latest(let lines):
            latestView(lines)
        case .topics(let topics, let note, let isLoading):
            topicsView(topics, note: note, isLoading: isLoading)
        }
    }

    private func latestView(_ lines: [ReviewsBlockModel.ReviewLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            kicker(words.latestKicker, color: .accentColor)
                .padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines) { line in
                    Rectangle().fill(OverviewColors.rule).frame(height: 1)
                    ReviewLineView(line: line)
                        .padding(.vertical, 12)
                }
                Rectangle().fill(OverviewColors.rule).frame(height: 1)
            }
            replyLink
                .padding(.top, 10)
        }
    }

    private func topicsView(_ topics: [ReviewsBlockModel.Topic], note: String, isLoading: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let heading = isWide ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            heading {
                kicker(words.topicsKicker, color: .accentColor)
                if isWide { Spacer(minLength: 0) }
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(isWide ? .trailing : .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .unredacted()
            }
            .padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(topics) { topic in
                    Rectangle().fill(OverviewColors.rule).frame(height: 1)
                    TopicRowView(
                        topic: topic, isWide: isWide, isOpen: open == topic.id, connectURL: connectURL,
                        toggle: { withAnimation(.easeOut(duration: 0.15)) { open = open == topic.id ? nil : topic.id } }
                    )
                    .id(topic.id)
                }
                Rectangle().fill(OverviewColors.rule).frame(height: 1)
            }
            .skeleton(isLoading)
        }
    }

    private var replyLink: some View {
        Button {
            if let connectURL { NSWorkspace.shared.open(connectURL) }
        } label: {
            Text(words.replyAction)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(connectURL == nil)
    }

    private func kicker(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.5)
            .foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Apple's summary

    private func summaryView(_ summary: ReviewsBlockModel.Quote) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle().fill(OverviewColors.rule).frame(width: 3)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    kicker(words.summaryKicker, color: .secondary)
                    if let date = summary.date {
                        Text(date).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                Text("\u{201C}\(summary.text)\u{201D}")
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 16)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(summary.spoken))
    }
}

// MARK: - Pills

private struct PillView: View {
    let pill: ReviewsBlockModel.Pill

    private var ink: Color {
        switch pill.direction {
        case .up: BuildStatus.succeeded.textTint
        case .down: BuildStatus.errored.textTint
        case .flat: .secondary
        }
    }

    private var fill: Color {
        switch pill.direction {
        case .up: BuildStatus.succeeded.tint.opacity(0.16)
        case .down: BuildStatus.errored.tint.opacity(0.16)
        case .flat: Color.secondary.opacity(0.16)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(pill.version)
                if let delta = pill.delta { Text(delta) }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(pill.isLatest ? ink.opacity(0.26) : fill, in: Capsule())
            Text(pill.since)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .padding(.leading, 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(pill.spoken))
    }
}

private struct ReviewPillsFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: widest, height: y + rowHeight), origins)
    }
}

// MARK: - Topics

enum ReviewsColors {
    static var low: Color { OverviewColors.mixed }
    static var middle: Color { Color.secondary.opacity(0.55) }
    static var high: Color { OverviewColors.succeeded }
    static var worry: Color { BuildStatus.errored.textTint }
    static var good: Color { BuildStatus.succeeded.textTint }

    /// One star to five: orange for one and two, grey for three, green for four and five, flat.
    static func segment(star: Int) -> (color: Color, opacity: Double) {
        switch star {
        case 1: (low, 1)
        case 2: (low, 0.6)
        case 3: (middle, 1)
        case 4: (high, 0.65)
        default: (high, 1)
        }
    }

    static func ink(stars rating: Int?) -> Color {
        guard let rating else { return .secondary }
        return rating <= 2 ? worry : rating == 3 ? .secondary : good
    }
}

private struct StarsBar: View {
    let distribution: [Int]
    static let width: CGFloat = 112

    var body: some View {
        let total = max(distribution.reduce(0, +), 1)
        HStack(spacing: 0) {
            ForEach(Array(distribution.enumerated()).filter { $0.element > 0 }, id: \.offset) { index, value in
                let style = ReviewsColors.segment(star: index + 1)
                Rectangle()
                    .fill(style.color.opacity(style.opacity))
                    .frame(width: Self.width * CGFloat(value) / CGFloat(total))
            }
        }
        .frame(width: Self.width, height: 8, alignment: .leading)
        .background(OverviewColors.rule)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}

private struct TopicRowView: View {
    let topic: ReviewsBlockModel.Topic
    let isWide: Bool
    let isOpen: Bool
    var connectURL: URL?
    let toggle: () -> Void

    private var nameInk: Color { topic.isWorrying ? ReviewsColors.worry : isOpen ? Color.accentColor : .primary }

    private var trendInk: Color {
        switch topic.trend {
        case .newSince?: topic.isWorrying ? ReviewsColors.worry : ReviewsColors.good
        case .noneSince?: (topic.average ?? 5) <= 3 ? ReviewsColors.good : .secondary
        case nil: .secondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) { header }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(topic.spoken))
                .accessibilityValue(Text(isOpen ? "Expanded" : "Collapsed"))
                .accessibilityAddTraits(.isButton)
            if isOpen {
                ExpandedReviews(topic: topic, connectURL: connectURL)
            }
        }
        .background(isOpen ? Color.accentColor.opacity(0.08) : .clear)
        .overlay(alignment: .leading) {
            Rectangle().fill(isOpen ? Color.accentColor : .clear).frame(width: 3)
        }
    }

    private var header: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .center, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(topic.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(nameInk)
                    .lineLimit(2)
                if let extract = topic.extract {
                    Text("\u{201C}\(extract)\u{201D}")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // In a narrow column the trend goes under the count and the bar: all three side by side did not fit.
            let figures = isWide ? AnyLayout(HStackLayout(alignment: .center, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            figures {
                HStack(spacing: 16) {
                    Text(ReviewsBlockWords().reviews(topic.count))
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: isWide ? 56 : 0, alignment: .leading)
                    StarsBar(distribution: topic.distribution)
                }
                if isWide || topic.trendText != nil {
                    Text(topic.trendText ?? "")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(trendInk)
                        .lineLimit(1)
                        .frame(width: isWide ? 150 : nil, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.leading, 16)
        .padding(.trailing, 16)
        .contentShape(.rect)
    }
}

private struct ExpandedReviews: View {
    let topic: ReviewsBlockModel.Topic
    var connectURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(topic.reviews) { line in
                Rectangle().fill(OverviewColors.rule).frame(height: 1)
                ReviewLineView(line: line)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
            }
            Rectangle().fill(OverviewColors.rule).frame(height: 1)
            Button {
                if let connectURL { NSWorkspace.shared.open(connectURL) }
            } label: {
                Text(ReviewsBlockWords().replyAction)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(connectURL == nil)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
        }
    }
}

private struct ReviewLineView: View {
    let line: ReviewsBlockModel.ReviewLine

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let rating = line.rating {
                    Text(String(repeating: "\u{2605}", count: rating) + String(repeating: "\u{2606}", count: max(0, 5 - rating)))
                        .font(.system(size: 12))
                        .tracking(1)
                        .foregroundStyle(ReviewsColors.ink(stars: rating))
                }
                if let title = line.title {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                }
            }
            if let body = line.body {
                Text(body)
                    .font(.system(size: 13))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !line.meta.isEmpty {
                Text(line.meta).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(line.spoken))
    }
}
