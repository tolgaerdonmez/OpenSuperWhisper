import AppKit
import XCTest
@testable import OpenSuperWhisper

/// The cursor streaming caption: where its anchor comes from (caret > field > pointer > screen),
/// how AX geometry becomes AppKit geometry on one or several displays, where the card lands near
/// screen edges, and when the mode replaces the bubble with the anchored card.
final class CursorCaptionTests: XCTestCase {

    // MARK: - Anchor priority

    private let primaryMaxY: CGFloat = 900
    private let fallbackVisible = CGRect(x: 0, y: 0, width: 1440, height: 870)
    private let mouse = CGPoint(x: 640, y: 420)

    private func anchor(caret: CGRect? = nil, field: CGRect? = nil, mouse: CGPoint? = nil) -> CursorCaptionAnchor {
        CursorCaptionGeometry.anchor(caretAX: caret,
                                     fieldAX: field,
                                     mouse: mouse,
                                     primaryScreenMaxY: primaryMaxY,
                                     fallbackVisibleFrame: fallbackVisible)
    }

    func testCaretWinsOverFieldAndPointer() {
        let caretAX = CGRect(x: 100, y: 50, width: 2, height: 18)
        let fieldAX = CGRect(x: 80, y: 30, width: 400, height: 30)
        let result = anchor(caret: caretAX, field: fieldAX, mouse: self.mouse)
        XCTAssertEqual(result.source, .caret)
        XCTAssertEqual(result.rect, CursorCaptionGeometry.cocoaRect(fromAX: caretAX, primaryScreenMaxY: primaryMaxY))
    }

    func testEmptyCaretFallsBackToTheFocusedField() {
        let emptyCaret = CGRect(x: 100, y: 50, width: 0, height: 0)
        let fieldAX = CGRect(x: 80, y: 30, width: 400, height: 30)
        let result = anchor(caret: emptyCaret, field: fieldAX, mouse: self.mouse)
        XCTAssertEqual(result.source, .field)
        XCTAssertEqual(result.rect, CursorCaptionGeometry.cocoaRect(fromAX: fieldAX, primaryScreenMaxY: primaryMaxY))
    }

    func testNoUsableFieldFallsBackToThePointer() {
        let result = anchor(caret: nil, field: nil, mouse: mouse)
        XCTAssertEqual(result.source, .mouse)
        XCTAssertEqual(result.rect.midX, mouse.x, accuracy: 0.01)
        XCTAssertEqual(result.rect.midY, mouse.y, accuracy: 0.01)
    }

    func testNoPointerFallsBackToTheVisibleScreen() {
        let result = anchor(caret: nil, field: nil, mouse: nil)
        XCTAssertEqual(result.source, .screenFallback)
        XCTAssertEqual(result.rect.midX, fallbackVisible.midX, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(result.rect.minY, fallbackVisible.minY)
        XCTAssertLessThanOrEqual(result.rect.maxY, fallbackVisible.maxY)
        XCTAssertLessThanOrEqual(result.rect.maxY, fallbackVisible.maxY - 60,
                                 "the screen fallback sits below the top edge, not behind the menu bar")
    }

    func testCaretWithWidthButNoHeightIsRejected() {
        let result = anchor(caret: CGRect(x: 10, y: 10, width: 4, height: 0),
                            field: CGRect(x: 20, y: 20, width: 200, height: 40))
        XCTAssertEqual(result.source, .field)
    }

    // MARK: - Coordinate conversion

    func testAXRectIsFlippedIntoAppKitCoordinates() {
        let ax = CGRect(x: 100, y: 50, width: 12, height: 18)
        let cocoa = CursorCaptionGeometry.cocoaRect(fromAX: ax, primaryScreenMaxY: primaryMaxY)
        XCTAssertEqual(cocoa.minX, 100, accuracy: 0.01)
        XCTAssertEqual(cocoa.width, 12, accuracy: 0.01)
        XCTAssertEqual(cocoa.height, 18, accuracy: 0.01)
        XCTAssertEqual(cocoa.minY, 900 - (50 + 18), accuracy: 0.01,
                       "the AX rect's bottom edge becomes the AppKit rect's bottom edge")
    }

    func testAXConversionWorksAcrossDisplays() {
        // A display placed to the right of the primary still shares the global AX origin at the
        // primary screen's top-left, so only Y flips around the primary height.
        let axOnSecondary = CGRect(x: 1600, y: 100, width: 2, height: 20)
        let cocoa = CursorCaptionGeometry.cocoaRect(fromAX: axOnSecondary, primaryScreenMaxY: primaryMaxY)
        XCTAssertEqual(cocoa.minX, 1600, accuracy: 0.01)
        XCTAssertEqual(cocoa.minY, 780, accuracy: 0.01)
        XCTAssertEqual(cocoa.maxY, 800, accuracy: 0.01)
    }

    // MARK: - Screen selection and card placement

    private let primary = CursorCaptionScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                              visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 870))
    private let secondary = CursorCaptionScreen(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                                visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1040))

    private func anchorRect(_ rect: CGRect, source: CursorCaptionAnchorSource = .caret) -> CursorCaptionAnchor {
        CursorCaptionAnchor(rect: rect, source: source)
    }

    func testCardSitsJustAboveTheCaretCenteredOnIt() {
        let caret = anchorRect(CGRect(x: 700, y: 300, width: 2, height: 20))
        let origin = CursorCaptionGeometry.cardOrigin(anchor: caret,
                                                      cardSize: CGSize(width: 200, height: 50),
                                                      screen: primary)
        XCTAssertEqual(origin.x, 701 - 100, accuracy: 0.5)
        XCTAssertEqual(origin.y, 300 + 20 + CursorCaptionGeometry.gap, accuracy: 0.5,
                       "the card's bottom edge leaves a small gap above the caret")
    }

    func testCardIsClampedToTheVisibleFrameNearTheRightEdge() {
        let caret = anchorRect(CGRect(x: 1435, y: 400, width: 2, height: 20))
        let origin = CursorCaptionGeometry.cardOrigin(anchor: caret,
                                                      cardSize: CGSize(width: 300, height: 50),
                                                      screen: primary)
        XCTAssertEqual(origin.x + 300, primary.visibleFrame.maxX - CursorCaptionGeometry.edgeMargin, accuracy: 0.5)
    }

    func testCardFlipsBelowWhenThereIsNoRoomAbove() {
        let caret = anchorRect(CGRect(x: 600, y: 850, width: 2, height: 20))
        let origin = CursorCaptionGeometry.cardOrigin(anchor: caret,
                                                      cardSize: CGSize(width: 200, height: 50),
                                                      screen: primary)
        XCTAssertEqual(origin.y + 50, caret.rect.minY - CursorCaptionGeometry.gap, accuracy: 0.5,
                       "below the caret with the same gap")
        XCTAssertLessThan(origin.y + 50, caret.rect.minY)
    }

    func testCardStaysAboveNearTheBottomEdge() {
        let caret = anchorRect(CGRect(x: 600, y: 100, width: 2, height: 20))
        let origin = CursorCaptionGeometry.cardOrigin(anchor: caret,
                                                      cardSize: CGSize(width: 200, height: 50),
                                                      screen: primary)
        XCTAssertEqual(origin.y, 100 + 20 + CursorCaptionGeometry.gap, accuracy: 0.5)
    }

    func testCardIsClampedInsideTheVisibleFrameNotTheFullScreen() {
        // A menu bar and dock leave visible height 870 rather than 900. A card too tall for either
        // side of the anchor is placed inside the visible frame, never under the menu bar.
        let caret = anchorRect(CGRect(x: 700, y: 400, width: 2, height: 20))
        let origin = CursorCaptionGeometry.cardOrigin(anchor: caret,
                                                      cardSize: CGSize(width: 200, height: 840),
                                                      screen: primary)
        XCTAssertGreaterThanOrEqual(origin.y, primary.visibleFrame.minY + CursorCaptionGeometry.edgeMargin)
        XCTAssertLessThanOrEqual(origin.y + 840, primary.visibleFrame.maxY - CursorCaptionGeometry.edgeMargin + 0.5)
    }

    func testAnchorOnSecondaryDisplayClampsToThatDisplay() {
        let onSecondary = anchorRect(CGRect(x: 3340, y: 500, width: 2, height: 20))
        let screen = CursorCaptionGeometry.screen(containing: onSecondary, screens: [primary, secondary])
        XCTAssertEqual(screen, secondary)
        let origin = CursorCaptionGeometry.cardOrigin(anchor: onSecondary,
                                                      cardSize: CGSize(width: 300, height: 50),
                                                      screen: screen!)
        XCTAssertGreaterThanOrEqual(origin.x, secondary.visibleFrame.minX + CursorCaptionGeometry.edgeMargin)
        XCTAssertLessThanOrEqual(origin.x + 300, secondary.visibleFrame.maxX - CursorCaptionGeometry.edgeMargin)
        XCTAssertGreaterThanOrEqual(origin.y, secondary.visibleFrame.minY + CursorCaptionGeometry.edgeMargin)
        XCTAssertLessThanOrEqual(origin.y + 50, secondary.visibleFrame.maxY - CursorCaptionGeometry.edgeMargin)
    }

    func testScreenSelectionPicksTheDisplayTheAnchorRestsOn() {
        let onPrimary = anchorRect(CGRect(x: 200, y: 200, width: 2, height: 20))
        XCTAssertEqual(CursorCaptionGeometry.screen(containing: onPrimary, screens: [primary, secondary]), primary)
        let atGap = anchorRect(CGRect(x: 1438, y: 200, width: 4, height: 20))
        XCTAssertEqual(CursorCaptionGeometry.screen(containing: atGap, screens: [primary, secondary]), secondary,
                       "an anchor straddling the boundary picks the display it overlaps")
    }

    func testOversizedCardIsStillClampedAndNeverClippedByOriginMath() {
        let caret = anchorRect(CGRect(x: 700, y: 300, width: 2, height: 20))
        let origin = CursorCaptionGeometry.cardOrigin(anchor: caret,
                                                      cardSize: CGSize(width: 3000, height: 50),
                                                      screen: primary)
        XCTAssertGreaterThanOrEqual(origin.x, primary.visibleFrame.minX + CursorCaptionGeometry.edgeMargin)
    }

    // MARK: - Mode and visibility state

    func testOffByDefaultKeepsTheNormalIndicator() {
        let presentation = CursorCaptionState.presentation(enabled: false,
                                                           state: .recording,
                                                           hasWords: true,
                                                           isConfirmingCancel: false)
        XCTAssertEqual(presentation, .standard)
        XCTAssertFalse(presentation.isCursorOnly)
        XCTAssertFalse(presentation.showsAnchoredCard)
    }

    func testOnDuringRecordingHidesTheBubbleAndShowsTheAnchoredCard() {
        let presentation = CursorCaptionState.presentation(enabled: true,
                                                           state: .recording,
                                                           hasWords: true,
                                                           isConfirmingCancel: false)
        XCTAssertEqual(presentation, .cursorOnly(showsCard: true))
        XCTAssertTrue(presentation.isCursorOnly)
        XCTAssertTrue(presentation.showsAnchoredCard)
    }

    func testEmptyStreamedTextHidesTheCardInCursorMode() {
        let presentation = CursorCaptionState.presentation(enabled: true,
                                                           state: .recording,
                                                           hasWords: false,
                                                           isConfirmingCancel: false)
        XCTAssertEqual(presentation, .cursorOnly(showsCard: false))
        XCTAssertTrue(presentation.isCursorOnly)
        XCTAssertFalse(presentation.showsAnchoredCard)
    }

    func testStopCancelAndConfirmingCancelHideTheCardCleanly() {
        for state in [RecordingState.decoding, .idle, .connecting] {
            let p = CursorCaptionState.presentation(enabled: true, state: state,
                                                    hasWords: true, isConfirmingCancel: false)
            XCTAssertEqual(p, .cursorOnly(showsCard: false), "\(state) hides the card")
        }
        let confirming = CursorCaptionState.presentation(enabled: true, state: .recording,
                                                         hasWords: true, isConfirmingCancel: true)
        XCTAssertEqual(confirming, .cursorOnly(showsCard: false))
    }

    func testErrorsAndInfoStillShowTheirMessageBubble() {
        for state in [RecordingState.error("No microphone available"),
                      .info("Copied — press ⌘V"), .busy] {
            let p = CursorCaptionState.presentation(enabled: true, state: state,
                                                    hasWords: false, isConfirmingCancel: false)
            XCTAssertEqual(p, .messageBubble, "\(state) still reaches the user")
        }
    }

    func testSwitchingModeMidRecordingFlipsThePresentation() {
        let on = CursorCaptionState.presentation(enabled: true, state: .recording,
                                                 hasWords: true, isConfirmingCancel: false)
        let off = CursorCaptionState.presentation(enabled: false, state: .recording,
                                                  hasWords: true, isConfirmingCancel: false)
        XCTAssertTrue(on.isCursorOnly)
        XCTAssertEqual(off, .standard)
    }

    func testCursorPlacementOnlyAppliesToTheCursorOnlyPresentation() {
        XCTAssertTrue(CursorCaptionState.presentation(enabled: true, state: .recording,
                                                      hasWords: false, isConfirmingCancel: false).isCursorOnly)
        XCTAssertFalse(CursorCaptionState.presentation(enabled: true, state: .error("boom"),
                                                       hasWords: false, isConfirmingCancel: false).isCursorOnly)
    }
}
