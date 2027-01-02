import AppKit
import ApplicationServices
import Foundation

/// Which Accessibility answer placed the cursor caption, for the diagnostic log and tests.
enum CursorCaptionAnchorSource: String, Equatable, Sendable {
    case caret
    case field
    case mouse
    case screenFallback
}

/// The anchor the caption card hangs above, in AppKit global screen coordinates.
///
/// A caret and a field are real rectangles; a pointer fallback is a zero-size rectangle at the
/// pointer, and the screen fallback is a zero-size point near the top of the visible screen.
struct CursorCaptionAnchor: Equatable, Sendable {
    let rect: CGRect
    let source: CursorCaptionAnchorSource
}

/// The geometry of one display in the same AppKit global coordinates as `CursorCaptionAnchor`.
struct CursorCaptionScreen: Equatable, Sendable {
    let frame: CGRect
    let visibleFrame: CGRect
}

/// Card sizing for the standalone cursor caption (no recording pill above it).
enum CursorCaptionCardLayout {
    /// Roughly the old compact pill width, so the first words already read as a card rather than
    /// a floating word; it grows with the text and caps at `LiveCaptionCardLayout.maxWidth`.
    static let minWidth: CGFloat = 152
}

/// Pure placement rules for the cursor caption. No Accessibility or AppKit screen queries live
/// here, so every branch (priority, conversion, screen selection, edge clamping) is unit-tested.
enum CursorCaptionGeometry {
    /// Small gap between the caret/field/pointer and the card, so it never covers typing.
    static let gap: CGFloat = 10
    /// Inset from a screen's visible frame so rounded corners and shadows are not clipped.
    static let edgeMargin: CGFloat = 8
    /// Where the no-pointer/no-AX fallback anchor sits below the top of the visible screen.
    static let fallbackTopInset: CGFloat = 120

    /// Converts an AX rectangle (Quartz global coordinates, origin at the top-left of the primary
    /// display, Y downward) to AppKit screen coordinates (origin at the primary display's
    /// bottom-left, Y upward). Works on every display because AX keeps one global top-left origin
    /// and AppKit's primary screen owns the Y flip.
    static func cocoaRect(fromAX rect: CGRect, primaryScreenMaxY: CGFloat) -> CGRect {
        CGRect(x: rect.minX,
               y: primaryScreenMaxY - rect.maxY,
               width: rect.width,
               height: rect.height)
    }

    static func isUsableCaret(_ rect: CGRect) -> Bool {
        rect.width.isFinite && rect.height.isFinite && rect.minX.isFinite && rect.minY.isFinite
            && rect.width >= 0 && rect.height > 0
    }

    static func isUsableField(_ rect: CGRect) -> Bool {
        rect.width.isFinite && rect.height.isFinite && rect.minX.isFinite && rect.minY.isFinite
            && rect.width > 0 && rect.height > 0
    }

    /// Picks the anchor in the order the feature asks for: caret, then the focused field's frame,
    /// then the pointer, then a sensible point on the visible screen.
    ///
    /// AX answers garbage on some apps (an empty caret at a corner, a zero frame). Those are
    /// rejected here rather than clamped into place, so a bad answer falls through to the next
    /// source instead of putting the card at random.
    static func anchor(caretAX: CGRect?,
                       fieldAX: CGRect?,
                       mouse: CGPoint?,
                       primaryScreenMaxY: CGFloat,
                       fallbackVisibleFrame: CGRect) -> CursorCaptionAnchor {
        if let caret = caretAX, isUsableCaret(caret) {
            return CursorCaptionAnchor(rect: cocoaRect(fromAX: caret, primaryScreenMaxY: primaryScreenMaxY),
                                       source: .caret)
        }
        if let field = fieldAX, isUsableField(field) {
            return CursorCaptionAnchor(rect: cocoaRect(fromAX: field, primaryScreenMaxY: primaryScreenMaxY),
                                       source: .field)
        }
        if let mouse, mouse.x.isFinite, mouse.y.isFinite {
            return CursorCaptionAnchor(rect: CGRect(x: mouse.x, y: mouse.y, width: 0, height: 0),
                                       source: .mouse)
        }
        let y = max(fallbackVisibleFrame.minY,
                    fallbackVisibleFrame.maxY - fallbackTopInset)
        return CursorCaptionAnchor(rect: CGRect(x: fallbackVisibleFrame.midX, y: y, width: 0, height: 0),
                                   source: .screenFallback)
    }

    /// The display the anchor belongs to: the one containing it, else the one it overlaps most,
    /// else the nearest one. nil only when there are no screens at all.
    static func screen(containing anchor: CursorCaptionAnchor,
                       screens: [CursorCaptionScreen]) -> CursorCaptionScreen? {
        guard !screens.isEmpty else { return nil }
        let point = CGPoint(x: anchor.rect.midX, y: anchor.rect.midY)
        if let containing = screens.first(where: { $0.frame.contains(point) }) {
            return containing
        }
        if let overlapping = screens
            .map({ ($0, $0.frame.intersection(anchor.rect).width * $0.frame.intersection(anchor.rect).height) })
            .filter({ $0.1 > 0 })
            .max(by: { $0.1 < $1.1 }) {
            return overlapping.0
        }
        return screens.min(by: {
            distanceSquared(from: point, to: $0.frame) < distanceSquared(from: point, to: $1.frame)
        })
    }

    private static func distanceSquared(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }

    /// Where the card's lower-left corner goes on `screen` for `anchor` and `cardSize`.
    ///
    /// Preference is above the anchor, horizontally centred, with `gap` between them. Near the
    /// top edge it flips below; when neither side has full room it picks the roomier side and
    /// clamps inside the visible frame, so the card never runs under the menu bar or off screen.
    static func cardOrigin(anchor: CursorCaptionAnchor,
                           cardSize: CGSize,
                           screen: CursorCaptionScreen,
                           gap: CGFloat = gap,
                           edgeMargin: CGFloat = edgeMargin) -> NSPoint {
        let visible = screen.visibleFrame
        let margin = max(0, edgeMargin)
        let availableWidth = max(0, visible.width - 2 * margin)
        let availableHeight = max(0, visible.height - 2 * margin)
        let width = min(max(0, cardSize.width), availableWidth)
        let height = min(max(0, cardSize.height), availableHeight)

        let minX = visible.minX + margin
        let maxX = max(minX, visible.maxX - margin - width)
        let x = min(max(anchor.rect.midX - width / 2, minX), maxX)

        let bottomLimit = visible.minY + margin
        let topLimit = max(bottomLimit, visible.maxY - margin)
        let aboveBottom = anchor.rect.maxY + gap
        let belowTop = anchor.rect.minY - gap - height
        let y: CGFloat
        if aboveBottom + height <= topLimit {
            y = aboveBottom
        } else if belowTop >= bottomLimit {
            y = belowTop
        } else {
            let spaceAbove = topLimit - aboveBottom
            let spaceBelow = (anchor.rect.minY - gap) - bottomLimit
            if spaceAbove >= spaceBelow {
                y = topLimit - height
            } else {
                y = bottomLimit
            }
        }
        let clampedY = min(max(y, bottomLimit), max(bottomLimit, topLimit - height))
        return NSPoint(x: x, y: clampedY)
    }
}

/// What the indicator window should draw: the normal bubble/card stack, only the anchored cursor
/// caption, or the one bubble that still carries a status message.
enum CursorCaptionPresentation: Equatable {
    case standard
    case cursorOnly(showsCard: Bool)
    case messageBubble

    var isCursorOnly: Bool {
        if case .cursorOnly = self { return true }
        return false
    }

    var showsAnchoredCard: Bool {
        if case .cursorOnly(let shows) = self { return shows }
        return false
    }
}

enum CursorCaptionState {
    /// Decides the presentation from the persisted mode, the recording state and whether any
    /// streamed words exist. Off always returns `.standard`, so the existing default path is
    /// untouched. On replaces the pill/caption stack with the anchored card; stop, cancel,
    /// empty text, idle and connecting keep the bubble hidden and show no card. Errors, info and
    /// busy messages still use the normal bubble so a failure is never silent.
    static func presentation(enabled: Bool,
                             state: RecordingState,
                             hasWords: Bool,
                             isConfirmingCancel: Bool) -> CursorCaptionPresentation {
        guard enabled else { return .standard }
        switch state {
        case .recording:
            return .cursorOnly(showsCard: hasWords && !isConfirmingCancel)
        case .idle, .connecting, .decoding:
            return .cursorOnly(showsCard: false)
        case .busy, .error, .info:
            return .messageBubble
        }
    }
}

/// The geometry the Accessibility probe reads for the focused element, still in AX coordinates.
struct CursorCaptionAXGeometry: Sendable {
    let caretAX: CGRect?
    let fieldAX: CGRect?
}

/// Reads only geometry from the frontmost app's focused text element: the caret bounds for
/// `AXSelectedTextRange` and, as fallback, the element frame. Never reads text, length or value.
/// A secure text field is refused before any geometry read, as `SecureTextFields` requires; Secure
/// Input can also make the AX requests fail, in which case the resolver falls back to the pointer.
///
/// Every AX call shares the short timeout below, so a wedged app cannot block for longer than one
/// timeout on the main thread at record start, and the polling probe runs off the main thread.
enum CursorCaptionAnchorProbe {
    /// Shorter than the pre-paste AX timeout: the caption follows the caret and is not worth a
    /// long main-thread wait; a slow app falls back to the pointer until it answers again.
    static let timeout: Float = 0.35

    /// Synchronous anchor snapshot for record start, on the main actor because it reads
    /// `NSScreen`/`NSEvent`. It does at most one AX round trip with `timeout` per attribute.
    @MainActor
    static func currentAnchor() -> CursorCaptionAnchor {
        let geometry = axGeometryForFrontmostApp()
        return resolveAnchor(from: geometry)
    }

    /// Polling snapshot: AX is asked off the main actor, then coordinates/pointer/screens are
    /// resolved back on the main actor.
    @MainActor
    static func currentAnchorAsync() async -> CursorCaptionAnchor {
        guard let front = NSWorkspace.shared.frontmostApplication else {
            return resolveAnchor(from: nil)
        }
        let pid = front.processIdentifier
        let isOwn = isOwnApp(front)
        let geometry = await Task.detached(priority: .userInitiated) {
            axGeometry(pid: pid, isOwnApp: isOwn)
        }.value
        return resolveAnchor(from: geometry)
    }

    @MainActor
    private static func resolveAnchor(from geometry: CursorCaptionAXGeometry?) -> CursorCaptionAnchor {
        let screens = NSScreen.screens
        let primaryMaxY = screens.first?.frame.maxY ?? 0
        let fallbackVisible = (NSScreen.main ?? screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CursorCaptionGeometry.anchor(caretAX: geometry?.caretAX,
                                                  fieldAX: geometry?.fieldAX,
                                                  mouse: NSEvent.mouseLocation,
                                                  primaryScreenMaxY: primaryMaxY,
                                                  fallbackVisibleFrame: fallbackVisible)
        Diag.mark("cursor caption anchor: \(anchor.source.rawValue) (\(Int(anchor.rect.minX)), \(Int(anchor.rect.minY))) \(Int(anchor.rect.width))×\(Int(anchor.rect.height))")
        return anchor
    }

    @MainActor
    private static func axGeometryForFrontmostApp() -> CursorCaptionAXGeometry? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        return axGeometry(pid: front.processIdentifier, isOwnApp: isOwnApp(front))
    }

    @MainActor
    private static func isOwnApp(_ app: NSRunningApplication) -> Bool {
        app.processIdentifier == ProcessInfo.processInfo.processIdentifier
            || app.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    /// Geometry-only AX read. Safe to call off the main actor: it touches only CoreFoundation /
    /// Accessibility objects, bounds and the secure-field predicate.
    ///
    /// All requests share one `timeout` budget: each gets what is left, and the first timeout
    /// ends the read so a wedged app cannot add one timeout per attribute to the main thread.
    nonisolated static func axGeometry(pid: pid_t, isOwnApp: Bool) -> CursorCaptionAXGeometry? {
        guard !isOwnApp, AXIsProcessTrusted() else { return nil }
        var budget = CursorCaptionAXBudget(timeout: Double(timeout))
        let app = AXUIElementCreateApplication(pid)

        guard let focusedRef = budget.copy(kAXFocusedUIElementAttribute, of: app),
              CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else { return nil }
        let element = focusedRef as! AXUIElement

        // A password box is not asked for its selection or frame, even though this read is only
        // geometry. A failed subrole question refuses for the same reason as in TextAroundCaret.
        let subrole = budget.answer(kAXSubroleAttribute, of: element)
        guard !SecureTextFields.isSecure(subrole.value as? String, error: subrole.error) else { return nil }

        let roleAnswer = budget.answer(kAXRoleAttribute, of: element)
        let role = roleAnswer.value as? String

        let rangeAnswer = budget.answer(kAXSelectedTextRangeAttribute, of: element)
        var hasSelection = false
        var caret: CGRect?
        if rangeAnswer.error == .success, let rangeRef = rangeAnswer.value,
           CFGetTypeID(rangeRef) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(rangeRef as! AXValue, .cfRange, &range) {
                hasSelection = true
                if let parameter = AXValueCreate(.cfRange, &range),
                   let answer = budget.copy(kAXBoundsForRangeParameterizedAttribute, for: parameter, of: element),
                   CFGetTypeID(answer) == AXValueGetTypeID() {
                    var rect = CGRect.zero
                    if AXValueGetValue(answer as! AXValue, .cgRect, &rect) { caret = rect }
                }
            }
        }

        let editableRole = role.map { FocusUtils.editableRoles.contains($0) } ?? false
        guard hasSelection || editableRole else { return nil }
        let field = frame(of: element, budget: &budget)
        return CursorCaptionAXGeometry(caretAX: caret, fieldAX: field)
    }

    private nonisolated static func frame(of element: AXUIElement, budget: inout CursorCaptionAXBudget) -> CGRect? {
        guard let positionRef = budget.copy(kAXPositionAttribute, of: element),
              let sizeRef = budget.copy(kAXSizeAttribute, of: element),
              CFGetTypeID(positionRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}


/// One shared time budget for a sequence of AX calls. Every call gets the remaining time as its
/// messaging timeout; a timeout marks the budget exhausted and skips the rest.
private struct CursorCaptionAXBudget {
    private let deadline: TimeInterval
    private var exhausted = false

    init(timeout: TimeInterval) {
        deadline = ProcessInfo.processInfo.systemUptime + timeout
    }

    mutating func copy(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        let answer = request(attribute, of: element, parameter: nil)
        return answer.error == .success ? answer.value : nil
    }

    mutating func copy(_ attribute: String, for parameter: CFTypeRef, of element: AXUIElement) -> CFTypeRef? {
        let answer = request(attribute, of: element, parameter: parameter)
        return answer.error == .success ? answer.value : nil
    }

    mutating func answer(_ attribute: String, of element: AXUIElement) -> (value: CFTypeRef?, error: AXError) {
        request(attribute, of: element, parameter: nil)
    }

    private mutating func request(_ attribute: String, of element: AXUIElement,
                                  parameter: CFTypeRef?) -> (value: CFTypeRef?, error: AXError) {
        guard !exhausted else { return (nil, .cannotComplete) }
        let left = deadline - ProcessInfo.processInfo.systemUptime
        guard left > 0 else {
            exhausted = true
            return (nil, .cannotComplete)
        }
        AXUIElementSetMessagingTimeout(element, Float(left))
        var value: CFTypeRef?
        let error: AXError
        if let parameter {
            error = AXUIElementCopyParameterizedAttributeValue(
                element, attribute as CFString, parameter, &value)
        } else {
            error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        }
        if error == .cannotComplete { exhausted = true }
        return (error == .success ? value : nil, error)
    }
}
