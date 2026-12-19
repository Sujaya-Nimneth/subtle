import AppKit
import SubtleCore
import SwiftUI

/// Turns wheel and trackpad gestures into cursor nudges instead of free
/// scrolling, which the smooth-scroll driver would immediately undo.
private final class TeleprompterScrollView: NSScrollView {

    var onScrollWheel: ((CGFloat, Bool) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        guard let onScrollWheel else {
            super.scrollWheel(with: event)
            return
        }
        onScrollWheel(event.scrollingDeltaY, event.hasPreciseScrollingDeltas)
    }
}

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
    /// Called with the token index when the speaker clicks a word.
    let onTokenTap: ((Int) -> Void)?
    /// Called with a signed word delta for wheel/trackpad nudging.
    let onScrollNudge: ((Int) -> Void)?

    static func focalOffset(height: CGFloat, fraction: CGFloat) -> CGFloat {
        height * min(max(fraction, 0.1), 0.9)
    }

    static func contentHeight(textHeight: CGFloat, viewport: CGFloat, fraction: CGFloat) -> CGFloat {
        let padding = viewport - focalOffset(height: viewport, fraction: fraction)
        return max(textHeight + padding, viewport)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = TeleprompterScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.onScrollWheel = { [weak coordinator = context.coordinator] delta, precise in
            coordinator?.handleScrollWheel(delta, precise: precise)
        }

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

        let clickRecognizer = NSClickGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleClick(_:))
        )
        textView.addGestureRecognizer(clickRecognizer)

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
            height: availableHeight,
            onTokenTap: onTokenTap,
            onScrollNudge: onScrollNudge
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
        private var lastCursorIndex: Int?
        private var needsFullCursorRestyle = true
        private var currentScript: TokenizedScript?
        private var onTokenTap: ((Int) -> Void)?
        private var onScrollNudge: ((Int) -> Void)?
        private var scrollAccumulator: CGFloat = 0

        /// Backward jumps larger than this rebuild the full style instead of
        /// restoring a range; resets and nudges stay incremental.
        private let fullRestyleBackwardThreshold = 12

        func attach(scrollView: NSScrollView, textView: NSTextView) {
            self.scrollView = scrollView
            self.textView = textView
        }

        func stop() {
            stopTimer()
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
            height: CGFloat,
            onTokenTap: ((Int) -> Void)?,
            onScrollNudge: ((Int) -> Void)?
        ) {
            guard let scrollView, let textView else { return }

            self.currentScript = script
            self.onTokenTap = onTokenTap
            self.onScrollNudge = onScrollNudge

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
                lastCursorIndex = nil
                needsFullCursorRestyle = true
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

        // MARK: Interaction

        /// Maps a click to the word under the pointer and reports its token.
        @objc func handleClick(_ recognizer: NSClickGestureRecognizer) {
            guard let textView,
                  let script = currentScript,
                  let onTokenTap,
                  let layoutManager = textView.layoutManager,
                  let container = textView.textContainer
            else { return }

            let pointInView = recognizer.location(in: textView)
            let origin = textView.textContainerOrigin
            let pointInContainer = NSPoint(
                x: pointInView.x - origin.x,
                y: pointInView.y - origin.y
            )

            guard layoutManager.usedRect(for: container).contains(pointInContainer) else {
                return
            }

            let glyphIndex = layoutManager.glyphIndex(for: pointInContainer, in: container)
            let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            let tokenIndex = script.tokens
                .first(where: { NSMaxRange($0.sourceRange) > characterIndex })?
                .index ?? script.tokens.last?.index

            guard let tokenIndex else { return }
            onTokenTap(tokenIndex)
        }

        func handleScrollWheel(_ deltaY: CGFloat, precise: Bool) {
            guard let onScrollNudge else { return }

            // Natural scrolling: negative deltas advance through the script.
            // Classic wheel notches report one unit, so scale them to points.
            let normalized = precise ? -deltaY : -deltaY * 12
            scrollAccumulator += normalized

            let threshold: CGFloat = 18
            let steps = Int(scrollAccumulator / threshold)
            guard steps != 0 else { return }

            scrollAccumulator -= CGFloat(steps) * threshold
            onScrollNudge(steps)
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
            guard let storage = textView.textStorage, storage.length > 0 else {
                lastCursorIndex = nil
                return
            }

            let cursor = max(0, cursorIndex)
            if !needsFullCursorRestyle,
               let lastCursorIndex,
               lastCursorIndex == cursor {
                return
            }

            let baseColor = NSColor(hex: settings.colorHex) ?? .white
            let dimColor = baseColor.withAlphaComponent(0.32)
            let currentColor = NSColor.white
            let currentBackground = NSColor.white.withAlphaComponent(0.14)
            let cueColor = NSColor.white.withAlphaComponent(0.42)

            let needsFullRestyle = needsFullCursorRestyle
                || lastCursorIndex == nil
                || cursor >= script.tokens.count
                || isLargeBackwardJump(
                    from: lastCursorIndex,
                    to: cursor,
                    tokenCount: script.tokens.count
                )
                || !canRestyleIncrementally(
                    script: script,
                    from: lastCursorIndex,
                    to: cursor
                )

            storage.beginEditing()

            if needsFullRestyle {
                applyFullCursorStyle(
                    script: script,
                    cursorIndex: cursor,
                    storage: storage,
                    baseColor: baseColor,
                    dimColor: dimColor,
                    currentColor: currentColor,
                    currentBackground: currentBackground,
                    cueColor: cueColor
                )
            } else if let previous = lastCursorIndex, previous < cursor {
                applyForwardCursorStyle(
                    script: script,
                    from: previous,
                    to: cursor,
                    storage: storage,
                    dimColor: dimColor,
                    currentColor: currentColor,
                    currentBackground: currentBackground
                )
            } else if let previous = lastCursorIndex {
                applyBackwardCursorStyle(
                    script: script,
                    from: previous,
                    to: cursor,
                    storage: storage,
                    baseColor: baseColor,
                    currentColor: currentColor,
                    currentBackground: currentBackground,
                    cueColor: cueColor
                )
            }

            storage.endEditing()

            lastCursorIndex = cursor
            needsFullCursorRestyle = false
        }

        /// Full restyle used when the script or render settings change, when
        /// the cursor reaches the end, or after a large backward jump.
        private func applyFullCursorStyle(
            script: TokenizedScript,
            cursorIndex: Int,
            storage: NSTextStorage,
            baseColor: NSColor,
            dimColor: NSColor,
            currentColor: NSColor,
            currentBackground: NSColor,
            cueColor: NSColor
        ) {
            let fullRange = NSRange(location: 0, length: storage.length)

            storage.addAttribute(.foregroundColor, value: baseColor, range: fullRange)
            storage.addAttribute(.backgroundColor, value: NSColor.clear, range: fullRange)

            for cue in script.cues where cue.range.length > 0 {
                let range = NSIntersectionRange(cue.range, fullRange)
                if range.length > 0 {
                    storage.addAttribute(.foregroundColor, value: cueColor, range: range)
                }
            }

            if cursorIndex >= script.tokens.count {
                storage.addAttribute(.foregroundColor, value: dimColor, range: fullRange)
            } else if let token = script.token(at: cursorIndex) {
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
        }

        /// Dims only the text between the previous active token and the new
        /// one, then styles the new active token. Cue text in that range is
        /// now behind the cursor, so the full-restyle dim color is correct.
        private func applyForwardCursorStyle(
            script: TokenizedScript,
            from previous: Int,
            to current: Int,
            storage: NSTextStorage,
            dimColor: NSColor,
            currentColor: NSColor,
            currentBackground: NSColor
        ) {
            guard let previousToken = script.token(at: previous),
                  let currentToken = script.token(at: current)
            else { return }

            let readStart = previousToken.sourceRange.location
            let readEnd = currentToken.sourceRange.location
            if readEnd > readStart {
                let range = NSIntersectionRange(
                    NSRange(location: readStart, length: readEnd - readStart),
                    NSRange(location: 0, length: storage.length)
                )
                if range.length > 0 {
                    storage.addAttribute(.foregroundColor, value: dimColor, range: range)
                    storage.addAttribute(.backgroundColor, value: NSColor.clear, range: range)
                }
            }

            styleActiveToken(
                currentToken,
                storage: storage,
                currentColor: currentColor,
                currentBackground: currentBackground
            )
        }

        /// Restores the base color for the text between the new cursor and the
        /// previous one, then styles the new active token. Cues in that range
        /// are now ahead of the cursor again, so their color is restored.
        private func applyBackwardCursorStyle(
            script: TokenizedScript,
            from previous: Int,
            to current: Int,
            storage: NSTextStorage,
            baseColor: NSColor,
            currentColor: NSColor,
            currentBackground: NSColor,
            cueColor: NSColor
        ) {
            guard let previousToken = script.token(at: previous),
                  let currentToken = script.token(at: current)
            else { return }

            let unreadStart = currentToken.sourceRange.location
            let unreadEnd = NSMaxRange(previousToken.sourceRange)
            if unreadEnd > unreadStart {
                let range = NSIntersectionRange(
                    NSRange(location: unreadStart, length: unreadEnd - unreadStart),
                    NSRange(location: 0, length: storage.length)
                )
                if range.length > 0 {
                    storage.addAttribute(.foregroundColor, value: baseColor, range: range)
                    storage.addAttribute(.backgroundColor, value: NSColor.clear, range: range)

                    for cue in script.cues where cue.range.length > 0 {
                        let intersection = NSIntersectionRange(cue.range, range)
                        if intersection.length > 0 {
                            storage.addAttribute(.foregroundColor, value: cueColor, range: intersection)
                        }
                    }
                }
            }

            styleActiveToken(
                currentToken,
                storage: storage,
                currentColor: currentColor,
                currentBackground: currentBackground
            )
        }

        private func styleActiveToken(
            _ token: ScriptToken,
            storage: NSTextStorage,
            currentColor: NSColor,
            currentBackground: NSColor
        ) {
            guard NSMaxRange(token.sourceRange) <= storage.length else { return }
            storage.addAttribute(.foregroundColor, value: currentColor, range: token.sourceRange)
            storage.addAttribute(.backgroundColor, value: currentBackground, range: token.sourceRange)
        }

        private func isLargeBackwardJump(
            from previous: Int?,
            to current: Int,
            tokenCount: Int
        ) -> Bool {
            guard let previous, current < previous else { return false }
            if previous >= tokenCount || current >= tokenCount { return true }
            return previous - current > fullRestyleBackwardThreshold
        }

        private func canRestyleIncrementally(
            script: TokenizedScript,
            from previous: Int?,
            to current: Int
        ) -> Bool {
            guard let previous,
                  previous != current,
                  let previousToken = script.token(at: previous),
                  let currentToken = script.token(at: current)
            else { return false }

            if current > previous {
                return currentToken.sourceRange.location >= previousToken.sourceRange.location
            }
            return currentToken.sourceRange.location <= previousToken.sourceRange.location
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

            // Reserve space below the last line so the final words can scroll
            // all the way up to the reading focal line instead of stopping at
            // the bottom edge of the panel.
            let contentHeight = ScriptTextView.contentHeight(
                textHeight: usedHeight + textView.textContainerInset.height * 2,
                viewport: settings.height, fraction: settings.focalLine
            )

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
            else {
                stopTimer()
                return
            }

            let index = cursorIndex >= script.tokens.count
                ? script.tokens.count - 1
                : max(0, cursorIndex)
            guard let token = script.token(at: index) else {
                stopTimer()
                return
            }

            layoutManager.ensureLayout(for: container)
            let glyphRange = layoutManager.glyphRange(
                forCharacterRange: token.sourceRange,
                actualCharacterRange: nil
            )
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
            rect.origin.y += textView.textContainerInset.height

            let visibleHeight = max(settings.height, 1)
            let focal = ScriptTextView.focalOffset(height: visibleHeight, fraction: settings.focalLine)
            let maxOffset = max(0, textView.frame.height - visibleHeight)
            let target = min(max(0, rect.midY - focal), maxOffset)

            let difference = abs(target - smoothScroll.currentOffset)
            smoothScroll.targetOffset = target

            if snap || difference > visibleHeight * 1.5 {
                smoothScroll.snap(to: target)
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: target))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                stopTimer()
            } else if difference >= 0.25 {
                // Only wake the 60 Hz driver while the scroll is actually
                // converging. A settled overlay has no timer running.
                startTimer()
            } else {
                // Close enough: settle exactly on the target and sleep.
                smoothScroll.snap(to: target)
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: target))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                stopTimer()
            }
        }

        // MARK: Scroll driver

        private func startTimer() {
            guard timer == nil else { return }
            lastTickTime = ProcessInfo.processInfo.systemUptime

            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                self?.tick()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        private func stopTimer() {
            timer?.invalidate()
            timer = nil
        }

        private func tick() {
            guard let scrollView, let textView else {
                stopTimer()
                return
            }

            let now = ProcessInfo.processInfo.systemUptime
            let delta = min(max(now - lastTickTime, 0), 0.1)
            lastTickTime = now
            guard delta > 0 else { return }

            let maxOffset = max(0, textView.frame.height - max(lastSettings.height, 1))
            let target = min(max(smoothScroll.targetOffset, 0), maxOffset)
            let offset = min(max(smoothScroll.update(deltaTime: delta), 0), maxOffset)

            scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
            scrollView.reflectScrolledClipView(scrollView.contentView)

            if abs(offset - target) < 0.25 {
                smoothScroll.snap(to: target)
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: target))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                stopTimer()
            }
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
