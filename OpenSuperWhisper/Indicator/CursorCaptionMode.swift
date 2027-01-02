import Combine
import Foundation

/// The persisted cursor-caption switch, mirrored as an observable object so the indicator window
/// and its manager react when Settings changes it mid-recording.
final class CursorCaptionMode: ObservableObject {
    static let shared = CursorCaptionMode()

    @Published private(set) var enabled: Bool

    private init() {
        enabled = AppPreferences.shared.cursorStreamingCaption
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else { return }
        self.enabled = enabled
    }

    func refreshFromPreferences() {
        setEnabled(AppPreferences.shared.cursorStreamingCaption)
    }
}
