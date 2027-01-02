import SwiftUI

/// A caption card attached under the recording bubble, built from the same Liquid Glass pieces
/// as `RecordingBubble`: clear/regular glass in a `GlassEffectContainer`, the same hairline rim
/// and dimming layer, the system `.materialize` entrance, and the bubble's own appearance and
/// morph springs. The app supplies the words and width; the package owns the glass surface.
@available(macOS 26.0, *)
public struct LiquidGlassCard<Content: View>: View {
    var width: CGFloat
    var cornerRadius: CGFloat
    var glass: GlassKind
    var rim: Double
    var dim: Double
    /// Whether the card is on screen. The hidden placeholder keeps the laid-out size while the
    /// glass materialises in or out, so the window never jumps around a forming shape.
    var visible: Bool
    var glassID: String
    @ViewBuilder var content: () -> Content

    @Namespace private var ns
    @Environment(\.colorScheme) private var colorScheme

    public init(width: CGFloat,
                cornerRadius: CGFloat = 18,
                glass: GlassKind = .regular,
                rim: Double = 0.45,
                dim: Double = 0.35,
                visible: Bool = true,
                glassID: String = "liveCaptionCard",
                @ViewBuilder content: @escaping () -> Content) {
        self.width = width
        self.cornerRadius = cornerRadius
        self.glass = glass
        self.rim = rim
        self.dim = dim
        self.visible = visible
        self.glassID = glassID
        self.content = content
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    /// Opposite the text colour: see RecordingBubble's `dim`.
    private var dimColor: Color { colorScheme == .dark ? .black : .white }

    public var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                content().hidden()
                if visible {
                    glassContent
                        .transition(.opacity)
                }
            }
        }
        .animation(RecordingBubble.appear, value: visible)
        .animation(RecordingBubble.morph, value: width)
    }

    private var glassContent: some View {
        content()
            // The rim is drawn inside the glass view (before `.glassEffect`) so it
            // materialises and resizes with the glass instead of sitting on another layer.
            .background { glassRimStroke(rim, in: shape) }
            .background { shape.fill(dimColor.opacity(dim)) }
            .glassEffect(glass.glass, in: .rect(cornerRadius: cornerRadius))
            .glassEffectID(glassID, in: ns)
            .glassEffectTransition(.materialize)
    }
}

/// The specular hairline shared by the recording pill and the caption card: brighter at the top,
/// faint at the bottom where the light leaves the glass.
@ViewBuilder
func glassRimStroke<S: InsettableShape>(_ strength: Double, in shape: S) -> some View {
    if strength > 0 {
        shape.strokeBorder(
            LinearGradient(colors: [.white.opacity(strength), .white.opacity(strength * 0.25),
                                    .white.opacity(strength * 0.5)],
                           startPoint: .top, endPoint: .bottom),
            lineWidth: 1)
    }
}
