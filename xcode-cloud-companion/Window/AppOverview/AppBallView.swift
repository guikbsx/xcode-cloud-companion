import SwiftUI

extension AppBallModel.Glyph {
    var systemImage: String {
        switch self {
        case .waiting, .inReview: "clock"
        case .processing: "clock.arrow.circlepath"
        case .event: "calendar"
        case .items: "square.stack"
        case .phased: "chart.pie"
        case .rejected: "xmark.circle"
        case .ready: "paperplane"
        case .notSent: "arrow.up.circle"
        case .check: "checkmark.circle"
        }
    }
}

/// The block that opens an app's page: a title that says the situation, then what waits for the developer and what is in Apple's
/// hands, each line a conclusion, its proof and a time. Two columns from 640 pt of its own width.
struct AppBallView: View {
    static let twoColumnWidth: CGFloat = 640
    /// What `cumulus://app/<id>#review` scrolls the page to.
    static let blockID = AppPageSection.review.anchor

    let model: AppBallModel
    /// The app's page in App Store Connect, for the button of a refusal.
    var connectURL: URL?
    /// Scrolls the page to the topic of the reviews the line points at.
    var openWatch: (String) -> Void = { _ in }
    @State private var width: CGFloat = 0

    private var isWide: Bool { width >= Self.twoColumnWidth }

    var body: some View {
        Group {
            switch model.content {
            case .hidden:
                EmptyView()
            case .loading:
                board.skeleton(true, label: "Reading the App Store…")
            case .forbidden:
                forbidden
            case .board:
                board
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(Self.blockID)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var board: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleView
            if model.hasColumns || model.content == .loading {
                columns
                    .padding(.top, isWide ? 28 : 20)
            }
            if let watch = model.watchLine {
                watchLine(watch)
                    .padding(.top, 14)
            }
            if model.hasColumns || model.content == .loading {
                Text(model.source)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                    .unredacted()
            }
        }
    }

    // MARK: Title

    private var titleView: some View {
        Text(attributedTitle)
            .font(.system(size: isWide ? 40 : 30, weight: .bold, design: .rounded))
            .tracking(isWide ? -0.4 : -0.3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilitySortPriority(10)
    }

    private var attributedTitle: AttributedString {
        var text = AttributedString()
        for part in model.title.parts {
            var piece = AttributedString(part.text)
            if part.isEmphasized { piece.foregroundColor = OverviewColors.ink(model.title.tone) }
            text += piece
        }
        return text
    }

    // MARK: Columns

    private var columns: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 22))
        return layout {
            column(heading: "For you", isYours: true)
                .padding(.trailing, isWide ? 24 : 0)
            if isWide {
                Rectangle().fill(OverviewColors.rule).frame(width: 1)
            }
            column(heading: "At Apple", isYours: false)
                .padding(.leading, isWide ? 24 : 0)
        }
    }

    private func column(heading: LocalizedStringKey, isYours: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading)
                .font(.system(size: 10, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.5)
                .foregroundStyle(isYours ? Color.accentColor : Color.secondary)
                .accessibilityAddTraits(.isHeader)
                .unredacted()
            let rows = isYours ? model.forYou : model.atApple
            let more = isYours ? model.forYouMore : model.atAppleMore
            VStack(alignment: .leading, spacing: 0) {
                if isYours, rows.isEmpty, let reassurance = model.reassurance {
                    reassuranceRow(reassurance)
                } else if rows.isEmpty {
                    Text(model.nothingAtApple)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.top, 12)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Rectangle().fill(OverviewColors.rule).frame(height: 1).padding(.vertical, 14)
                    }
                    AppBallRowView(row: row, connectURL: connectURL)
                        .padding(.top, index == 0 ? 12 : 0)
                }
                if more > 0 {
                    Text(AppBallWords().more(more))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.top, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func reassuranceRow(_ reassurance: AppBallModel.Reassurance) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AppBallGlyph(glyph: .check, tone: .good)
            VStack(alignment: .leading, spacing: 3) {
                Text(reassurance.text)
                    .font(.system(size: 14, weight: .semibold))
                if let next = reassurance.next {
                    Text(next)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.top, 12)
    }

    private func watchLine(_ line: AppBallModel.WatchLine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { openWatch(line.id) } label: {
                HStack(spacing: 3) {
                    Text("See the topics")
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).accessibilityHidden(true)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var forbidden: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text("This key cannot read the App Store state.").fontWeight(.semibold)
            } icon: {
                Image(systemName: "lock").foregroundStyle(.secondary)
            }
            Text("Cumulus will not ask again until it restarts.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The icon at the head of a line: a shape and a colour.
struct AppBallGlyph: View {
    let glyph: AppBallModel.Glyph
    let tone: OverviewHeadline.Tone
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        Image(systemName: glyph.systemImage)
            .font(.system(size: 15, weight: .regular))
            .foregroundStyle(redaction.isSkeleton ? Color.skeleton : OverviewColors.ink(tone))
            .frame(width: 18, height: 18)
            .padding(.top, 1)
            .accessibilityHidden(true)
    }
}

struct AppBallRowView: View {
    let row: AppBallModel.Row
    var connectURL: URL?
    @State private var width: CGFloat = 0

    private var hasTrailing: Bool { row.trailing != nil || row.meter != nil || row.steps != nil }
    private var isSideBySide: Bool { width >= 360 }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AppBallGlyph(glyph: row.glyph, tone: row.tone)
            let layout = isSideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    texts
                    if row.action != nil, let connectURL {
                        Link("Open in App Store Connect", destination: connectURL)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.top, 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if hasTrailing {
                    trailing
                        .frame(width: isSideBySide ? 160 : nil, alignment: isSideBySide ? .trailing : .leading)
                        .accessibilityHidden(true)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(row.conclusion)
                .font(.system(size: 14, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let proof = row.proof {
                Text(proof)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let comparison = row.comparison {
                Text(comparison)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
    }

    private var trailing: some View {
        VStack(alignment: isSideBySide ? .trailing : .leading, spacing: 2) {
            if let text = row.trailing {
                Text(text)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            if let meter = row.meter {
                AppBallMeterView(meter: meter)
                    .frame(width: 140, height: 34)
                Text(meter.caption)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(isSideBySide ? .trailing : .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let steps = row.steps {
                AppBallStepsView(steps: steps)
                    .padding(.top, 5)
            }
        }
    }
}

/// The usual range as a bar on a thin axis, and a dot for where this one is; past the range the dot is orange.
struct AppBallMeterView: View {
    let meter: AppBallModel.Meter
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let axis = Color.primary.opacity(0.14)
            let barColor = Color.primary.opacity(0.4)
            let y: CGFloat = 10
            context.fill(Path(CGRect(x: 0, y: y - 0.5, width: width, height: 1)), with: .color(axis))
            let start = meter.barStart * width
            let end = meter.barEnd * width
            context.stroke(Path { $0.move(to: CGPoint(x: start, y: y)); $0.addLine(to: CGPoint(x: end, y: y)) }, with: .color(barColor), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            let dot = meter.marker * width
            let color = redaction.isSkeleton ? Color.skeleton : (meter.isBeyond ? BuildStatus.errored.tint : Color.accentColor)
            let ring = Path(ellipseIn: CGRect(x: dot - 6, y: y - 6, width: 12, height: 12))
            context.fill(ring, with: .color(Color(nsColor: .windowBackgroundColor)))
            context.fill(Path(ellipseIn: CGRect(x: dot - 4, y: y - 4, width: 8, height: 8)), with: .color(color))
            let label = Color.secondary
            context.draw(context.resolve(Text(meter.shortest).font(.system(size: 9)).foregroundStyle(label)), at: CGPoint(x: start, y: 22), anchor: .top)
            context.draw(context.resolve(Text(meter.longest).font(.system(size: 9)).foregroundStyle(label)), at: CGPoint(x: end, y: 22), anchor: .top)
        }
        .accessibilityHidden(true)
    }
}

/// The seven days of a phased release; the ones reached are filled.
struct AppBallStepsView: View {
    let steps: AppBallModel.Steps
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...AppBallModel.Steps.count, id: \.self) { day in
                RoundedRectangle(cornerRadius: 2)
                    .fill(fill(day))
                    .frame(width: 12, height: 8)
            }
        }
        .accessibilityHidden(true)
    }

    private func fill(_ day: Int) -> Color {
        if redaction.isSkeleton { return .skeleton }
        guard day <= steps.day else { return Color.primary.opacity(0.14) }
        return steps.isPaused && day == steps.day ? BuildStatus.errored.tint : Color.accentColor
    }
}
