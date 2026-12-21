---
id: chat-spacing-from-winlabui
engine: grep
files: ["WinLab/**/*.swift"]
pattern: '\.lineSpacing\((?!ChatSize\.)|\benum MessageSpacing\b|static (let|var) (bubble(Vertical|Horizontal)|lineSpacing|blockGap|itemGap|inRun|newRun|sendInset|sendButton|inputHeight)\b'
source: Loki, 2026-12-21 (bubble padding, line and paragraph spacing too tight again in build 6; NYCU-WinLab/ui#183)
---

The words of a message and the input row take their numbers from WinLabUI
(`ChatSize`, `FieldGeometry`), the values Loki approved in the Kilo app. The
app neither sets a line spacing of its own nor keeps its own table of
spacings: a new value goes into WinLabUI, where the catalogue draws it beside
the web chat.

## Bad

`.lineSpacing(6)`, or `enum MessageSpacing { static let bubbleVertical: CGFloat = 12 }` in the app

## Good

`.lineSpacing(ChatSize.lineSpacing)`, or `MessageBubble`, whose padding is `ChatSize.bubblePaddingH` and `ChatSize.bubblePaddingV`
