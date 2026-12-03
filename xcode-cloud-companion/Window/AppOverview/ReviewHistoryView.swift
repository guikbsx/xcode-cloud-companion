import SwiftUI

/// The history of an app's reviews, under a rule and with no card: a sentence, then one column per submission, each with a bar for
/// the wait (grey) and one for the review (blue), each on its own scale. A narrow block keeps the four most recent.
struct ReviewHistoryView: View {
    static let narrowWidth: CGFloat = 560
    static let columnWidth: CGFloat = 150

    let model: ReviewHistoryModel
    /// The app's distribution page in App Store Connect: Apple has no address for one version that Cumulus can check.
    var connectURL: URL?
    @State private var width: CGFloat = 0

    private var limit: Int { width > 0 && width < Self.narrowWidth ? ReviewHistoryModel.narrowColumnLimit : ReviewHistoryModel.columnLimit }

    var body: some View {
        let layout = model.layout(limit: limit)
        let words = ReviewHistoryWords()
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(OverviewColors.rule).frame(height: 1)
            sentence
                .padding(.top, 24)
            HStack(alignment: .top, spacing: 12) {
                ForEach(layout.columns) { placed in
                    ReviewHistoryColumnView(placed: placed, waitMedian: layout.waitMedian, reviewMedian: layout.reviewMedian, connectURL: connectURL)
                        .frame(maxWidth: Self.columnWidth, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            keys(words)
                .padding(.top, 12)
            Text(model.legend)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var sentence: some View {
        var text = AttributedString()
        for part in model.sentence {
            var piece = AttributedString(part.text)
            if part.isEmphasized { piece.foregroundColor = Color.accentColor }
            text += piece
        }
        return Text(text)
            .font(.system(size: 17, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilitySortPriority(10)
    }

    private func keys(_ words: ReviewHistoryWords) -> some View {
        HStack(spacing: 14) {
            key(words.waitKey) { RoundedRectangle(cornerRadius: 2).fill(ReviewHistoryColors.wait).frame(width: 10, height: 6) }
            key(words.reviewKey) { RoundedRectangle(cornerRadius: 2).fill(ReviewHistoryColors.review).frame(width: 10, height: 6) }
            key(words.medianKey) { Rectangle().fill(ReviewHistoryColors.median).frame(width: 1, height: 10) }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func key<Mark: View>(_ title: String, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: 5) {
            mark()
            Text(title)
        }
    }
}

enum ReviewHistoryColors {
    static var wait: Color { Color.primary.opacity(0.3) }
    static var review: Color { OverviewColors.running }
    static var median: Color { Color.secondary }
    static var track: Color { Color.primary.opacity(0.07) }
}

private struct ReviewHistoryColumnView: View {
    let placed: ReviewHistoryModel.Placed
    let waitMedian: Double?
    let reviewMedian: Double?
    var connectURL: URL?
    @Environment(\.openURL) private var openURL

    private var column: ReviewHistoryModel.Column { placed.column }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 3) {
            ReviewHistoryTrack(fraction: placed.waitFraction, isOngoing: column.wait?.isOngoing ?? false, median: waitMedian, fill: ReviewHistoryColors.wait)
            caption(column.waitText, isHole: placed.waitFraction == nil)
            ReviewHistoryTrack(fraction: placed.reviewFraction, isOngoing: column.review?.isOngoing ?? false, median: reviewMedian, fill: ReviewHistoryColors.review)
                .padding(.top, 5)
            caption(column.reviewText, isHole: placed.reviewFraction == nil)
            HStack(spacing: 4) {
                Text(column.version)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(column.outcome == .rejected ? BuildStatus.failed.textTint : Color.primary)
                    .lineLimit(1)
                if column.outcome == .rejected {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(BuildStatus.failed.tint)
                }
            }
            .padding(.top, 6)
            if let sent = column.sentText {
                Text(sent)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let outcome = column.outcomeText, column.outcome != .approved {
                Text(outcome)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(outcomeInk)
                    .lineLimit(1)
            }
            if column.outcome == .rejected {
                Text("Open in App Store Connect")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        Group {
            if let connectURL {
                Button { openURL(connectURL) } label: { content }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isLink)
            } else {
                content
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(column.spoken)
    }

    private var outcomeInk: Color {
        switch column.outcome {
        case .rejected: BuildStatus.failed.textTint
        case .inProgress: BuildStatus.running.textTint
        default: Color.secondary
        }
    }

    private func caption(_ text: String, isHole: Bool) -> some View {
        Text(text)
            .font(.system(size: 10))
            .monospacedDigit()
            .foregroundStyle(isHole ? Color.secondary.opacity(0.7) : Color.secondary)
            .lineLimit(1)
    }
}

/// One bar on its own track: filled to its share, dashed while it runs, empty when it was not seen; a thin mark at the median.
private struct ReviewHistoryTrack: View {
    let fraction: Double?
    let isOngoing: Bool
    let median: Double?
    let fill: Color
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        Canvas { context, size in
            let track = CGRect(x: 0, y: 2, width: size.width, height: 8)
            context.fill(Path(roundedRect: track, cornerRadius: 2), with: .color(ReviewHistoryColors.track))
            if let fraction {
                let bar = CGRect(x: 0, y: 2, width: max(2, size.width * fraction), height: 8)
                let color = redaction.isSkeleton ? Color.skeleton : fill
                if isOngoing {
                    let path = Path(roundedRect: bar.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 2)
                    context.fill(path, with: .color(color.opacity(0.18)))
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                } else {
                    context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(color))
                }
            }
            if let median {
                let x = min(size.width - 0.5, max(0.5, size.width * median))
                context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: 12)), with: .color(ReviewHistoryColors.median))
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}
