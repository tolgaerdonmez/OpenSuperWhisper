import SwiftUI

/// The live transcript while a recording streams, in its own card above the recording pill.
///
/// The card's only job is showing the transcription: no dot, no elapsed time, no status line.
/// The recording state stays on the pill (dot, waveform, label, controls). Glass and legacy
/// surfaces each get the material they already use, so the card reads as part of the same
/// indicator family.
struct IndicatorLiveCaptionCard: View {
    enum Style {
        case liquidGlass
        case legacy
    }

    let confirmed: String
    let volatile: String
    var style: Style

    @Environment(\.textScaleFactor) private var scale
    @Environment(\.colorScheme) private var colorScheme

    private var hasWords: Bool { !confirmed.isEmpty || !volatile.isEmpty }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }
    private var dimColor: Color { colorScheme == .dark ? .black : .white }

    var body: some View {
        if hasWords {
            card
        }
    }

    @ViewBuilder private var card: some View {
        switch style {
        case .liquidGlass:
            if #available(macOS 26.0, *) {
                content
                    .background { rim }
                    .background { shape.fill(dimColor.opacity(0.35)) }
                    .glassEffect(.regular, in: .rect(cornerRadius: 18))
            } else {
                legacyCard
            }
        case .legacy:
            legacyCard
        }
    }

    /// The pinned 3-line caption, capped and faded by `LiveCaptionText` itself.
    private var content: some View {
        LiveCaptionText(confirmed: confirmed, volatile: volatile, fontSize: 13, lines: 3)
            .padding(.horizontal, 14 * CGFloat(scale))
            .padding(.vertical, 10 * CGFloat(scale))
            .frame(width: 420, alignment: .leading)
    }

    private var legacyCard: some View {
        content
            .background { LegacyBubbleSurface(shape: AnyShape(shape)) }
    }

    private var rim: some View {
        shape.strokeBorder(
            LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.1125), .white.opacity(0.225)],
                           startPoint: .top, endPoint: .bottom),
            lineWidth: 1)
    }
}
