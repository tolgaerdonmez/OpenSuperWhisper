import AppKit
import XCTest
@testable import OpenSuperWhisper

/// The live caption card hangs under the indicator pill, starts as narrow as the pill, grows
/// symmetrically with the words up to a capped width, then wraps to its pinned three lines. Its
/// glass surface and transitions come from the repo's LiquidGlass component package, not a
/// separate look.
final class IndicatorLiveCaptionCardTests: XCTestCase {

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // OpenSuperWhisperTests
            .deletingLastPathComponent()  // repo root
    }

    private func source(_ relativePath: String) throws -> String {
        try String(contentsOf: repoRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func slice(_ text: String, from start: String, to end: String) throws -> String {
        let startRange = try XCTUnwrap(text.range(of: start))
        let endRange = try XCTUnwrap(text.range(of: end, range: startRange.lowerBound..<text.endIndex))
        return String(text[startRange.lowerBound..<endRange.lowerBound])
    }

    // MARK: - Width and wrapping

    private let scale: CGFloat = 1
    private let bubbleWidth: CGFloat = 152
    private let maxWidth: CGFloat = 420

    func testShortTextStartsAtTheBubbleWidth() {
        let width = LiveCaptionCardLayout.width(for: "hi", fontSize: 13, scale: scale,
                                                minWidth: bubbleWidth, maxWidth: maxWidth)
        XCTAssertEqual(width, bubbleWidth, accuracy: 0.5,
                       "the card starts as narrow as the recording bubble")
    }

    func testCardGrowsHorizontallyAsTextArrives() {
        let short = LiveCaptionCardLayout.width(for: "hello", fontSize: 13, scale: scale,
                                                minWidth: bubbleWidth, maxWidth: maxWidth)
        let mediumText = "hello there this is a longer live transcription"
        let medium = LiveCaptionCardLayout.width(for: mediumText, fontSize: 13, scale: scale,
                                                 minWidth: bubbleWidth, maxWidth: maxWidth)
        let longText = mediumText + " and it keeps going with more words"
        let long = LiveCaptionCardLayout.width(for: longText, fontSize: 13, scale: scale,
                                               minWidth: bubbleWidth, maxWidth: maxWidth)
        XCTAssertGreaterThan(medium, short)
        XCTAssertGreaterThan(long, medium)
        XCTAssertLessThanOrEqual(long, maxWidth)
    }

    func testCardStopsGrowingAtTheMaxWidthSoTheTextWraps() {
        let longText = String(repeating: "hello there this is a long dictation ", count: 12)
        let width = LiveCaptionCardLayout.width(for: longText, fontSize: 13, scale: scale,
                                                minWidth: bubbleWidth, maxWidth: maxWidth)
        XCTAssertEqual(width, maxWidth, accuracy: 0.5,
                       "the card caps at its max width instead of continuing horizontally")

        let innerWidth = maxWidth - 2 * LiveCaptionCardLayout.horizontalPadding * scale
        let font = NSFont.systemFont(ofSize: LiveCaptionCardLayout.fontSize * scale)
        let bounding = (longText as NSString).boundingRect(
            with: CGSize(width: innerWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font])
        let lineHeight = AgentLiveCaption.lineHeight(pointSize: LiveCaptionCardLayout.fontSize * scale)
        XCTAssertGreaterThan(bounding.height, lineHeight * 1.5,
                             "once capped, longer text wraps onto new lines")
    }

    func testTheBubbleWidthWinsIfItIsWiderThanTheCap() {
        let width = LiveCaptionCardLayout.width(for: "hello there", fontSize: 13, scale: scale,
                                                minWidth: 520, maxWidth: maxWidth)
        XCTAssertEqual(width, 520, accuracy: 0.5,
                       "the card never becomes narrower than the pill it hangs under")
    }

    func testDisplayTextMatchesTheCaptionStableTail() {
        XCTAssertEqual(LiveCaptionCardLayout.displayText(confirmed: "hello", volatile: "world"),
                       "hello world")
        XCTAssertEqual(LiveCaptionCardLayout.displayText(confirmed: "", volatile: "hello"),
                       "hello")
        XCTAssertEqual(LiveCaptionCardLayout.displayText(confirmed: "hello", volatile: ""),
                       "hello")
        let long = String(repeating: "word ", count: 200)
        XCTAssertEqual(LiveCaptionCardLayout.displayText(confirmed: long, volatile: "tail"),
                       LiveCaptionText.stableTail(long) + " tail")
    }

    // MARK: - Window anchoring

    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    func testGrowingCardKeepsTheBubbleBottomFixed() {
        let withoutCard = IndicatorWindowManager.anchoredOrigin(
            windowSize: CGSize(width: 420, height: 120), anchorCenterX: 700,
            anchorBottomY: 600, belowBubble: 0, anchorFromTop: false,
            anchorTopY: 900, screenFrame: screen)
        let withCard = IndicatorWindowManager.anchoredOrigin(
            windowSize: CGSize(width: 420, height: 190), anchorCenterX: 700,
            anchorBottomY: 600, belowBubble: 70, anchorFromTop: false,
            anchorTopY: 900, screenFrame: screen)
        XCTAssertEqual(withoutCard.y, 600, accuracy: 0.5)
        XCTAssertEqual(withCard.y + 70, 600, accuracy: 0.5,
                       "the window drops below the pill so the pill itself stays put")
        XCTAssertEqual(withCard.x, 700 - 210, accuracy: 0.5)
    }

    func testCardExpandsSymmetricallyFromTheBubbleCenter() {
        let narrow = IndicatorWindowManager.anchoredOrigin(
            windowSize: CGSize(width: 152, height: 120), anchorCenterX: 700,
            anchorBottomY: 600, belowBubble: 70, anchorFromTop: false,
            anchorTopY: 900, screenFrame: screen)
        let wide = IndicatorWindowManager.anchoredOrigin(
            windowSize: CGSize(width: 420, height: 120), anchorCenterX: 700,
            anchorBottomY: 600, belowBubble: 70, anchorFromTop: false,
            anchorTopY: 900, screenFrame: screen)
        XCTAssertEqual(narrow.x + 152 / 2, wide.x + 420 / 2, accuracy: 0.5,
                       "both sides grow outward from the same centre")
    }

    func testCardAndBubbleAreClampedInsideTheScreen() {
        let nearBottom = IndicatorWindowManager.anchoredOrigin(
            windowSize: CGSize(width: 420, height: 120), anchorCenterX: 30,
            anchorBottomY: 30, belowBubble: 70, anchorFromTop: false,
            anchorTopY: 900, screenFrame: screen)
        XCTAssertEqual(nearBottom.x, screen.minX, accuracy: 0.5)
        XCTAssertEqual(nearBottom.y, screen.minY, accuracy: 0.5,
                       "a card below the bubble is lifted into the screen rather than cut off")

        let nearRight = IndicatorWindowManager.anchoredOrigin(
            windowSize: CGSize(width: 420, height: 120), anchorCenterX: 1430,
            anchorBottomY: 600, belowBubble: 70, anchorFromTop: false,
            anchorTopY: 900, screenFrame: screen)
        XCTAssertEqual(nearRight.x + 420, screen.maxX, accuracy: 0.5)
    }

    // MARK: - Liquid Glass system

    func testCardIsBuiltFromTheLiquidGlassDesignSystem() throws {
        let glass = try source("LiquidGlass/Sources/LiquidGlass/LiquidGlassCard.swift")
        XCTAssertTrue(glass.contains("GlassEffectContainer"),
                      "the card joins the glass container system")
        XCTAssertTrue(glass.contains(".glassEffectTransition(.materialize)"),
                      "show/hide uses the system glass materialize transition")
        XCTAssertTrue(glass.contains("RecordingBubble.appear"),
                      "appearance reuses the bubble's Liquid Glass entrance timing")
        XCTAssertTrue(glass.contains("RecordingBubble.morph"),
                      "width growth reuses the bubble's Liquid Glass resize spring")

        let card = try source("OpenSuperWhisper/Indicator/LiveCaptionCard.swift")
        XCTAssertTrue(card.contains("LiquidGlassCard("),
                      "the app draws the glass card with the package component")
        XCTAssertTrue(card.contains("LiveCaptionCardLayout.width"),
                      "card width follows the shared layout rules")
        XCTAssertFalse(card.contains("frame(width: 420"),
                       "the old fixed-width card is gone")
    }

    func testCardIsBelowTheBubbleInGlassAndLegacy() throws {
        let window = try source("OpenSuperWhisper/Indicator/IndicatorWindow.swift")

        let glass = try slice(window, from: "private var glassBubbleContent", to: "private var classicBubble")
        let glassPill = try XCTUnwrap(glass.range(of: "RecordingBubble("))
        let glassCard = try XCTUnwrap(glass.range(of: "IndicatorLiveCaptionCard"))
        XCTAssertLessThan(glassPill.lowerBound, glassCard.lowerBound,
                          "the glass caption card is rendered after the pill, below it")

        let legacy = try slice(window, from: "private var legacyRecordingBubble", to: "private var notchRecordingBubble")
        let legacyPill = try XCTUnwrap(legacy.range(of: "legacyRecordingRow"))
        let legacyCard = try XCTUnwrap(legacy.range(of: "IndicatorLiveCaptionCard"))
        XCTAssertLessThan(legacyPill.lowerBound, legacyCard.lowerBound,
                          "the legacy caption card is rendered after its pill, below it")
    }

    func testWindowManagerReceivesHowFarTheBubbleSitsAboveTheContentBottom() throws {
        let window = try source("OpenSuperWhisper/Indicator/IndicatorWindow.swift")
        XCTAssertTrue(window.contains("onContentResize"),
                      "the view reports its measured size to the window manager")
        let manager = try source("OpenSuperWhisper/Indicator/IndicatorWindowManager.swift")
        XCTAssertTrue(manager.contains("belowBubble"),
                      "the manager anchors the bubble, not the card's bottom edge")
        XCTAssertTrue(manager.contains("anchoredOrigin("),
                      "window placement uses the tested anchor math")
    }
}
