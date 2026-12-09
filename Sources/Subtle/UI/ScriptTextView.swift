import AppKit
import SubtleCore
import SwiftUI

/// TextKit-based script renderer.
///
/// A single `NSTextView` gives precise per-range highlighting and fast layout
/// for long scripts. A 60 Hz timer drives a critically damped scroll so the
/// active word stays anchored on the reading focal line instead of jumping.
struct ScriptTextView: NSViewRepresentable {

    let script: TokenizedScript
    let cursorIndex: Int
    let fontSize: Double
    let lineHeightMultiple: Double
    let textColorHex: String
    let columnWidth: Double
    let smoothness: Double
    let focalLineFraction: Double
    let availableWidth: CGFloat
    let availableHeight: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder

        let textView = NSTextView(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = true
        textView.usesFontPanel = false
        textView.usesFindPanel = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.heightTracksTextView = false
        textView.textContainer?.containerSize = NSSize(
            width: 400,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainerInset = NSSize(width: 18, height: 10)
        textView.enabledTextCheckingTypes = 0
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false

        scrollView.documentView = textView
        context.coordinator.attach(scrollView: scrollView, textView: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.update(
            script: script,
            cursorIndex: cursorIndex,
            fontSize: fontSize,
            lineHeightMultiple: lineHeightMultiple,
            textColorHex: textColorHex,
            columnWidth: columnWidth,
            smoothness: smoothness,
            focalLineFraction: focalLineFraction,
            width: availableWidth,
            height: availableHeight
        )
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.stop()
    }

    // MARK: - Coordinator

    final class Coordinator {

        private struct RenderSettings: Equatable {
            var fontSize: Double = 28
            var lineHeight: Double = 1.25
            var colorHex: String = "#FFFFFF"
            var columnWidth: Double = 0.86
            var smoothness: Double = 0.82
            var focalLine: Double = 0.38
            var width: CGFloat = 0
            var height: CGFloat = 0
        }

        private weak var scrollView: NSScrollView?
        private weak var textView: NSTextView?
        private var timer: Timer?
        private var smoothScroll = SmoothScrollModel()
        private var lastTickTime: TimeInterval = ProcessInfo.processInfo.systemUptime
        private var signature: String = ""
        private var lastSource: String?
        private var lastSettings = RenderSettings()
        private var hasPositioned = false

        func attach(scrollView: NSScrollView, textView: NSTextView) {
            self.scrollView = scrollView
            self.textView = textView
            startTimer()
        }

        func stop() {
            timer?.invalidate()
            timer = nil
        }

        deinit {
            stop()
        }

        func update(
            script: TokenizedScript,
            cursorIndex: Int,
            fontSize: Double,
            lineHeightMultiple: Double,
            textColorHex: String,
            columnWidth: Double,
            smoothness: Double,
            focalLineFraction: Double,
            width: CGFloat,
            height: CGFloat
        ) {
            guard let scrollView, let textView else { return }

            let settings = RenderSettings(
                fontSize: fontSize,
                lineHeight: lineHeightMultiple,
                colorHex: textColorHex,
                columnWidth: columnWidth,
                smoothness: smoothness,
                focalLine: focalLineFraction,
                width: max(width, 80),
                height: max(height, 60)
            )

            // Width and column width are handled by the layout pass; keeping
            // them out of the signature avoids rebuilding the text on every
            // frame of the notch expansion animation.
            let newSignature = [
                String(script.source.hashValue),
                String(settings.fontSize),
                String(settings.lineHeight),
                settings.colorHex
            ].joined(separator: "|")

            let needsRebuild = newSignature != signature || script.source != lastSource

            lastSettings = settings
            smoothScroll.responsiveness = settings.smoothness

            if needsRebuild {
                signature = newSignature
                lastSource = script.source
                build(script: script, settings: settings, textView: textView)
                hasPositioned = false
            }

            applyCursorStyle(
                script: script,
                cursorIndex: cursorIndex,
                settings: settings,
                textView: textView
            )
            updateSizing(settings: settings, textView: textView)
            updateTarget(
                script: script,
                cursorIndex: cursorIndex,
                settings: settings,
                textView: textView,
                scrollView: scrollView,
                snap: !hasPositioned
            )
            hasPositioned = true
        }

        // MARK: Rendering

        private func build(
            script: TokenizedScript,
            settings: RenderSettings,
            textView: NSTextView
        ) {
            let baseFont = Self.baseFont(size: settings.fontSize)
            let baseColor = NSColor(hex: settings.colorHex) ?? .white

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = settings.lineHeight
            paragraph.paragraphSpacing = settings.fontSize * 0.35
            paragraph.alignment = .left
            paragraph.lineBreakMode = .byWordWrapping

            let attributes: [NSAttributedString.Key: Any] = [
                .font: baseFont,
                .foregroundColor: baseColor,
                .paragraphStyle: paragraph
            ]

            let attributed = NSMutableAttributedString(string: script.source, attributes: attributes)

            let cueFont = Self.italicFont(size: settings.fontSize * 0.82)
            let cueColor = NSColor.white.withAlphaComponent(0.42)
            for cue in script.cues where cue.range.length > 0 {
                attributed.addAttributes(
                    [.font: cueFont, .foregroundColor: cueColor],
                    range: cue.range
                )
            }

            textView.textStorage?.setAttributedString(attributed)
        }

        private func applyCursorStyle(
            script: TokenizedScript,
            cursorIndex: Int,
            settings: RenderSettings,
            textView: NSTextView
        ) {
            guard let storage = textView.textStorage, storage.length > 0 else { return }

            let baseColor = NSColor(hex: settings.colorHex) ?? .white
            let dimColor = baseColor.withAlphaComponent(0.32)
            let currentColor = NSColor.white
            let currentBackground = NSColor.white.withAlphaComponent(0.14)
            let cueColor = NSColor.white.withAlphaComponent(0.42)

            let fullRange = NSRange(location: 0, length: storage.length)

            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: baseColor, range: fullRange)
            storage.addAttribute(.backgroundColor, value: NSColor.clear, range: fullRange)

            for cue in script.cues where cue.range.length > 0 {
                storage.addAttribute(.foregroundColor, value: cueColor, range: cue.range)
            }

            if cursorIndex >= script.tokens.count {
                storage.addAttribute(.foregroundColor, value: dimColor, range: fullRange)
            } else if let token = script.token(at: max(0, cursorIndex)) {
                let readLength = min(token.sourceRange.location, storage.length)
                if readLength > 0 {
                    storage.addAttribute(
                        .foregroundColor,
                        value: dimColor,
                        range: NSRange(location: 0, length: readLength)
                    )
                }
                if NSMaxRange(token.sourceRange) <= storage.length {
                    storage.addAttribute(.foregroundColor, value: currentColor, range: token.sourceRange)
                    storage.addAttribute(.backgroundColor, value: currentBackground, range: token.sourceRange)
                }
            }

            storage.endEditing()
        }

        private func updateSizing(settings: RenderSettings, textView: NSTextView) {
            let width = max(settings.width, 80)
            let clampedColumn = min(max(settings.columnWidth, 0.4), 1)
            let inset = max(12, width * (1 - clampedColumn) / 2)

            textView.textContainerInset = NSSize(width: inset, height: 10)
            textView.textContainer?.containerSize = NSSize(
                width: max(40, width - inset * 2),
                height: CGFloat.greatestFiniteMagnitude
            )

            guard let layoutManager = textView.layoutManager,
                  let container = textView.textContainer
            else { return }

            layoutManager.ensureLayout(for: container)
            let usedHeight = layoutManager.usedRect(for: container).height
            let contentHeight = max(usedHeight + textView.textContainerInset.height * 2, settings.height)

            if abs(textView.frame.width - width) > 0.5
                || abs(textView.frame.height - contentHeight) > 0.5 {
                textView.setFrameSize(NSSize(width: width, height: contentHeight))
            }
        }

        private func updateTarget(
            script: TokenizedScript,
            cursorIndex: Int,
            settings: RenderSettings,
            textView: NSTextView,
            scrollView: NSScrollView,
            snap: Bool
        ) {
            guard !script.tokens.isEmpty,
                  let layoutManager = textView.layoutManager,
                  let container = textView.textContainer
            else { return }

            let index = cursorIndex >= script.tokens.count
                ? script.tokens.count - 1
                : max(0, cursorIndex)
            guard let token = script.token(at: index) else { return }

            layoutManager.ensureLayout(for: container)
            let glyphRange = layoutManager.glyphRange(
                forCharacterRange: token.sourceRange,
                actualCharacterRange: nil
            )
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
            rect.origin.y += textView.textContainerInset.height

            let visibleHeight = max(settings.height, 1)
            let focal = visibleHeight * min(max(settings.focalLine, 0.1), 0.9)
            let maxOffset = max(0, textView.frame.height - visibleHeight)
            let target = min(max(0, rect.midY - focal), maxOffset)

            let difference = abs(target - smoothScroll.currentOffset)
            smoothScroll.targetOffset = target

            if snap || difference > visibleHeight * 1.5 {
                smoothScroll.snap(to: target)
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: target))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }

        // MARK: Scroll driver

        private func startTimer() {
            timer?.invalidate()
            lastTickTime = ProcessInfo.processInfo.systemUptime

            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                self?.tick()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        private func tick() {
            guard let scrollView, let textView else { return }

            let now = ProcessInfo.processInfo.systemUptime
            let delta = min(max(now - lastTickTime, 0), 0.1)
            lastTickTime = now
            guard delta > 0 else { return }

            let maxOffset = max(0, textView.frame.height - max(lastSettings.height, 1))
            let offset = min(max(smoothScroll.update(deltaTime: delta), 0), maxOffset)

            scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        // MARK: Fonts

        private static func baseFont(size: Double) -> NSFont {
            let pointSize = CGFloat(size)
            let base = NSFont.systemFont(ofSize: pointSize, weight: .medium)
            if let descriptor = base.fontDescriptor.withDesign(.rounded),
               let font = NSFont(descriptor: descriptor, size: pointSize) {
                return font
            }
            return base
        }

        private static func italicFont(size: Double) -> NSFont {
            let pointSize = CGFloat(size)
            let base = NSFont.systemFont(ofSize: pointSize, weight: .regular)
            let descriptor = base.fontDescriptor.withSymbolicTraits(.italic)
            return NSFont(descriptor: descriptor, size: pointSize) ?? base
        }
    }
}
