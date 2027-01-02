import SwiftUI
import LiquidGlass

/// The live caption card's sizing rules: starts as narrow as the pill it hangs under, widens
/// symmetrically with the recognised words up to `maxWidth`, then holds that width so the
/// three-line `LiveCaptionText` wraps instead of stretching across the screen.
enum LiveCaptionCardLayout {
    static let fontSize: CGFloat = 13
    static let lines = 3
    /// Gap between the pill and the card; also the card's top padding.
    static let spacing: CGFloat = 8
    static let horizontalPadding: CGFloat = 14
    static let verticalPadding: CGFloat = 10
    static let cornerRadius: CGFloat = 18
    static let maxWidth: CGFloat = 420

    static func displayText(confirmed: String, volatile: String) -> String {
        let settled = LiveCaptionText.stableTail(confirmed)
        let separator = settled.isEmpty || volatile.isEmpty ? "" : " "
        return settled + separator + volatile
    }

    static func width(for text: String,
                      fontSize: CGFloat = LiveCaptionCardLayout.fontSize,
                      scale: CGFloat = 1,
                      minWidth: CGFloat,
                      maxWidth: CGFloat = LiveCaptionCardLayout.maxWidth) -> CGFloat {
        let floor = max(0, minWidth)
        let ceiling = max(maxWidth, floor)
        guard !text.isEmpty else { return floor }
        let font = NSFont.systemFont(ofSize: fontSize * scale)
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        let ideal = measured + 2 * horizontalPadding * scale
        return min(max(floor, ideal), ceiling)
    }
}

/// The live transcript while a recording streams, in its own Liquid Glass card under the pill.
///
/// The card's only job is showing the transcription: no dot, no elapsed time, no status line.
/// The recording state stays on the pill. Glass uses the repo's `LiquidGlassCard` component (the
/// same material, rim, `.materialize` entrance and morph spring as `RecordingBubble`), while the
/// legacy theme keeps its own surface with the same sizing and pinned caption rules.
struct IndicatorLiveCaptionCard: View {
    enum Style {
        case liquidGlass
        case legacy
    }

    let confirmed: String
    let volatile: String
    var style: Style
    /// The pill's compact width, so the card begins with the bubble's footprint.
    var minWidth: CGFloat
    /// Whether the card should be on screen. When false, the card materialises out with its last
    /// words still laid out, then collapses after the glass transition.
    var visible: Bool
    /// Top padding inside the card's own stack. Attached under the pill it is the gap between
    /// them; standalone at the cursor the window itself already carries that gap, so it is 0.
    var topInset: CGFloat

    @Environment(\.textScaleFactor) private var scale
    @State private var rendered: RenderedText?
    @State private var shown = false
    @State private var hideTask: Task<Void, Never>?

    private struct RenderedText: Equatable {
        let confirmed: String
        let volatile: String
    }

    private static let collapseDelay: TimeInterval = 0.3

    init(confirmed: String, volatile: String, style: Style, minWidth: CGFloat,
         visible: Bool = true, topInset: CGFloat = LiveCaptionCardLayout.spacing) {
        self.confirmed = confirmed
        self.volatile = volatile
        self.style = style
        self.minWidth = minWidth
        self.visible = visible
        self.topInset = topInset
        let hasWords = !confirmed.isEmpty || !volatile.isEmpty
        _rendered = State(initialValue: hasWords ? RenderedText(confirmed: confirmed, volatile: volatile) : nil)
        // When a caller hands the card words already (previews, direct use), show them on the
        // first render; in the indicator the view is mounted before any words arrive, so the
        // first words still animate through `updateVisibility`.
        _shown = State(initialValue: visible && hasWords)
    }

    private var scaleFactor: CGFloat { CGFloat(scale) }
    private var hasWords: Bool { !confirmed.isEmpty || !volatile.isEmpty }
    private var wantsVisible: Bool { visible && hasWords }

    var body: some View {
        ZStack {
            if let rendered {
                card(rendered)
                    .padding(.top, topInset)
            }
        }
        .onAppear { updateVisibility() }
        .onChange(of: confirmed) { _, _ in updateVisibility() }
        .onChange(of: volatile) { _, _ in updateVisibility() }
        .onChange(of: visible) { _, _ in updateVisibility() }
        .onDisappear {
            hideTask?.cancel()
            hideTask = nil
        }
    }

    private func updateVisibility() {
        if wantsVisible {
            hideTask?.cancel()
            hideTask = nil
            let next = RenderedText(confirmed: confirmed, volatile: volatile)
            if rendered != next { rendered = next }
            if !shown {
                withAnimation(animation) { shown = true }
            }
        } else if shown {
            withAnimation(animation) { shown = false }
            scheduleCollapse()
        } else if rendered != nil && !hasWords {
            scheduleCollapse()
        }
    }

    private func scheduleCollapse() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.collapseDelay))
            guard !Task.isCancelled else { return }
            if !wantsVisible {
                rendered = nil
                shown = false
            }
        }
    }

    private var animation: Animation {
        switch style {
        case .liquidGlass:
            if #available(macOS 26.0, *) { return RecordingBubble.appear }
            return .smooth(duration: 0.28)
        case .legacy:
            return .spring(response: 0.35, dampingFraction: 0.72)
        }
    }

    private func card(_ text: RenderedText) -> some View {
        let targetWidth = LiveCaptionCardLayout.width(
            for: LiveCaptionCardLayout.displayText(confirmed: text.confirmed, volatile: text.volatile),
            fontSize: LiveCaptionCardLayout.fontSize,
            scale: scaleFactor,
            minWidth: minWidth,
            maxWidth: LiveCaptionCardLayout.maxWidth * scaleFactor)
        let content = captionContent(text, width: targetWidth)

        return Group {
            switch style {
            case .liquidGlass:
                if #available(macOS 26.0, *) {
                    LiquidGlassCard(width: targetWidth,
                                    cornerRadius: LiveCaptionCardLayout.cornerRadius,
                                    visible: shown) { content }
                } else {
                    legacyCard(content, width: targetWidth)
                }
            case .legacy:
                legacyCard(content, width: targetWidth)
            }
        }
    }

    /// The pinned 3-line caption, capped and faded by `LiveCaptionText` itself. The frame width
    /// includes the card's padding, so the text wraps inside the same inner width the measured
    /// card offers.
    private func captionContent(_ text: RenderedText, width: CGFloat) -> some View {
        LiveCaptionText(confirmed: text.confirmed,
                        volatile: text.volatile,
                        fontSize: LiveCaptionCardLayout.fontSize,
                        lines: LiveCaptionCardLayout.lines)
            .padding(.horizontal, LiveCaptionCardLayout.horizontalPadding * scaleFactor)
            .padding(.vertical, LiveCaptionCardLayout.verticalPadding * scaleFactor)
            .frame(width: width, alignment: .leading)
    }

    private func legacyCard(_ content: some View, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: LiveCaptionCardLayout.cornerRadius, style: .continuous)
        return ZStack {
            content.hidden()
            if shown {
                content
                    .background { LegacyBubbleSurface(shape: AnyShape(shape)) }
                    .transition(.opacity)
            }
        }
        .animation(animation, value: shown)
        .animation(animation, value: width)
    }
}
