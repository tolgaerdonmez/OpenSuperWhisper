# Live text at cursor

An optional visual mode for streaming dictation (Parakeet / tinyASR). Off by default in
Settings → Dictation → While dictating → **Show live text at cursor**.

When it is on and the streaming caption is active, the floating recording bubble/pill is not
shown. The same Liquid Glass `IndicatorLiveCaptionCard` (or the legacy card in the legacy theme)
is placed above the frontmost app's focused text input or pointer, and keeps updating with the
streamed words. This is a visual overlay only: the finished dictation is still inserted by the
normal paste/typing path, unchanged.

## Position sources

The caption anchor is chosen in this order:

1. **Caret** — `AXSelectedTextRange` + `AXBoundsForRange` on the focused UI element of the
   frontmost app, when the returned rect has height. AX top-left global coordinates are flipped
   around the primary display's height into AppKit coordinates.
2. **Focused field frame** — the focused text element's `AXPosition` + `AXSize`, used when the app
   exposes a selection but no usable caret bounds (many web/Electron fields).
3. **Mouse pointer** — when no text input or caret geometry is available, or when Accessibility is
   not allowed.
4. **Visible screen fallback** — top-centre of the main screen's visible frame when even the
   pointer is unavailable.

The card prefers a small gap above the anchor, flips below it near the top edge, is centred on the
anchor, and is clamped to the visible frame (menu bar/dock excluded) of the display containing the
anchor. Width follows the existing 152–420pt card rules and wraps to three pinned lines. During a
recording the anchor is re-read off the main thread every 0.3 s so it follows focus changes; all AX
requests share a 0.35 s budget and a timeout falls back to the pointer instead of blocking.

## Limitations

- Apps that do not expose AX carets (Chrome content, Electron fields, some terminals) fall back to
  the focused element frame; if that frame is the whole window or zero-size, the card falls back to
  the pointer.
- Secure Input fields and password boxes refuse AX geometry; the caption falls back to the pointer
  and never reads the field's text.
- Multiple displays are handled by selecting the display the anchor is on and clamping to its
  visible frame; if a display arrangement changes mid-recording the next probe picks it up.
- Stop, cancel, empty streamed text, idle and connecting hide the card cleanly (the window is
  ordered out after the materialise-out). While the Esc cancel confirmation is armed the card is
  hidden; status errors/info/busy from the pipeline still use the normal message bubble so a
  failure is not silent.
- Toggling the setting mid-recording switches live between the normal bubble and the cursor-only
  card. An agent-panel take that keeps the indicator off screen keeps the cursor card hidden too.
