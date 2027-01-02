import XCTest

/// The non-notch indicators show live words in a separate caption card (the user's pick B,
/// without the Home card's red dot or timer): the card's only job is the transcription, while
/// the pill keeps its normal recording elements.
final class IndicatorLiveTextTests: XCTestCase {

    private var sourceRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // OpenSuperWhisperTests
            .deletingLastPathComponent()  // repo root
            .appendingPathComponent("OpenSuperWhisper")
    }

    private func source(_ relativePath: String) throws -> String {
        try String(contentsOf: sourceRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    /// Slice one computed property / function out of IndicatorWindow.swift so a check is about
    /// that branch and not another state's copy of the same words.
    private func slice(_ text: String, from start: String, to end: String) throws -> String {
        let startRange = try XCTUnwrap(text.range(of: start))
        let endRange = try XCTUnwrap(text.range(of: end, range: startRange.lowerBound..<text.endIndex))
        return String(text[startRange.lowerBound..<endRange.lowerBound])
    }

    func testCaptionCardContainsOnlyTheTranscription() throws {
        let card = try source("Indicator/LiveCaptionCard.swift")
        XCTAssertTrue(card.contains("LiveCaptionText("), "the card draws the shared live caption")
        XCTAssertTrue(card.contains("IndicatorLiveCaptionCard"),
                      "the card is a reusable view for the glass and legacy surfaces")
        for forbidden in ["Circle()", "Timer", "clock", "\"Listening…\"", "0:"] {
            XCTAssertFalse(card.contains(forbidden),
                           "the transcription panel has no red dot, timer or listening header: \(forbidden)")
        }
    }

    func testGlassShowsLiveTextInTheCaptionCardNotInsideThePill() throws {
        let window = try source("Indicator/IndicatorWindow.swift")
        let glass = try slice(window, from: "private var glassBubbleContent", to: "private var classicBubble")
        XCTAssertTrue(glass.contains("IndicatorLiveCaptionCard"),
                      "the glass bubble shows words in the separate card above the pill")
        XCTAssertFalse(glass.contains("liveCaption"),
                       "the pill no longer takes the live transcript as its own caption")
        XCTAssertTrue(glass.contains("RecordingBubble("), "the recording pill stays the same")
    }

    func testLegacyShowsTheCardInsteadOfReplacingItsRowWithPlainText() throws {
        let window = try source("Indicator/IndicatorWindow.swift")
        XCTAssertFalse(window.contains("Text(streaming.confirmedText).foregroundColor(.primary)"),
                       "the old inline legacy caption that dropped the label and meter is gone")
        XCTAssertTrue(window.contains("IndicatorLiveCaptionCard(confirmed: streaming.confirmedText"),
                      "legacy uses the same caption card as glass")
        XCTAssertTrue(window.contains("style: .legacy"), "legacy keeps its own surface style")
    }

    func testNotchAndFauxNotchUseThePinnedLiveCaption() throws {
        let window = try source("Indicator/IndicatorWindow.swift")
        let count = window.components(separatedBy: "LiveCaptionText(confirmed: streaming.confirmedText").count - 1
        XCTAssertGreaterThanOrEqual(count, 2,
                                    "both the physical notch apron and the drawn faux notch use LiveCaptionText")
    }
}
