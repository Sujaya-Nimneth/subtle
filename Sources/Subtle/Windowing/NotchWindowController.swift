import AppKit
import Combine
import SubtleCore
import SwiftUI

/// Owns the notch panel, its hover behavior, and all geometry updates.
///
/// The controller is deliberately UI-agnostic about the overlay's contents:
/// the application injects the SwiftUI root view with `setRootView(_:)` after
/// constructing the controller, which lets that view observe both the
/// controller and the app state.
@MainActor
public final class NotchWindowController: ObservableObject {

    @Published public private(set) var isExpanded = false
    @Published public private(set) var isVisible = false
    @Published public private(set) var controlsRevealed = false
    @Published public private(set) var layout: NotchLayout?
    @Published public private(set) var targetScreenName: String?

    /// While presenting, hover-exit must not collapse the overlay.
    public var isPinned: Bool = false {
        didSet {
            if isPinned {
                collapseTask?.cancel()
            } else {
                scheduleCollapseIfOutside()
            }
        }
    }

    let panel: NotchPanel
    let hoverPanel: HoverStripPanel
    private let container: HoverTrackingView
    private let hoverContainer: HoverTrackingView
    private let hostingView: NSHostingView<AnyView>

    private var settings: AppSettings
    private var collapseTask: Task<Void, Never>?
    private var frameAnimationTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private let orderFront: @MainActor (NSPanel) -> Void

    public init(settings: AppSettings, orderFront: @escaping @MainActor (NSPanel) -> Void = { $0.orderFrontRegardless() }) {
        self.orderFront = orderFront
        self.settings = settings
        self.panel = NotchPanel(contentRect: .zero)
        self.hoverPanel = HoverStripPanel()
        self.container = HoverTrackingView(frame: .zero)
        self.hoverContainer = HoverTrackingView(frame: .zero)
        self.hostingView = NSHostingView(rootView: AnyView(EmptyView()))

        hostingView.sizingOptions = []
        hostingView.autoresizingMask = [.width, .height]
        hostingView.frame = container.bounds
        container.addSubview(hostingView)
        panel.contentView = container
        hoverPanel.contentView = hoverContainer

        container.onEnter = { [weak self] in self?.handlePointerEntered() }
        container.onExit = { [weak self] in self?.handlePointerExited() }
        hoverContainer.onEnter = { [weak self] in self?.handlePointerEntered() }
        hoverContainer.onExit = { [weak self] in self?.handlePointerExited() }

        applyStealth()
        observeScreenChanges()
    }

    deinit {
        collapseTask?.cancel()
        frameAnimationTask?.cancel()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Content

    /// Injects the SwiftUI overlay. Called once during app startup.
    public func setRootView(_ view: AnyView) {
        hostingView.rootView = view
    }

    // MARK: - Settings

    public func apply(settings newSettings: AppSettings) {
        let previous = settings
        settings = newSettings

        if previous.clickThrough != newSettings.clickThrough {
            controlsRevealed = false
        }

        applyStealth()
        applyClickThrough()

        let geometryChanged = previous.overlayWidth != newSettings.overlayWidth
            || previous.overlayHeight != newSettings.overlayHeight
            || previous.targetDisplayID != newSettings.targetDisplayID

        if geometryChanged {
            reposition()
        }
    }

    // MARK: - Visibility

    public func show(expanded: Bool = true, animated: Bool = true) {
        reposition()
        guard layout != nil else { return }

        isVisible = true
        orderFront(panel)
        if settings.clickThrough {
            orderFront(hoverPanel)
        }
        setExpanded(expanded, animated: animated)
        applyClickThrough()
    }

    public func hide() {
        collapseTask?.cancel()
        frameAnimationTask?.cancel()
        isExpanded = false
        isVisible = false
        controlsRevealed = false
        isPinned = false
        hoverPanel.orderOut(nil)
        panel.orderOut(nil)
        applyClickThrough()
    }

    public func toggle() {
        if isVisible {
            hide()
        } else {
            show(expanded: true)
        }
    }

    public func expand(animated: Bool = true) {
        setExpanded(true, animated: animated)
    }

    public func collapse(animated: Bool = true) {
        setExpanded(false, animated: animated)
    }

    public func setExpanded(_ expanded: Bool, animated: Bool) {
        guard let layout else { return }

        guard isExpanded != expanded else {
            applyClickThrough()
            return
        }

        isExpanded = expanded
        let target = expanded ? layout.expandedFrame : layout.collapsedFrame

        if animated {
            animatePanel(to: target, duration: expanded ? 0.30 : 0.22)
        } else {
            frameAnimationTask?.cancel()
            panel.setFrame(target, display: true)
        }

        applyClickThrough()
    }

    // MARK: - Geometry

    public func reposition() {
        frameAnimationTask?.cancel()

        guard let screen = ScreenGeometry.preferredScreen(targetDisplayID: settings.targetDisplayID) else {
            return
        }

        let metrics = ScreenGeometry.metrics(for: screen)
        let newLayout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: CGFloat(settings.overlayWidth),
            expandedContentHeight: CGFloat(settings.overlayHeight)
        )

        layout = newLayout
        targetScreenName = screen.localizedName
        panel.hasShadow = !newLayout.hasPhysicalNotch

        let frame = isExpanded ? newLayout.expandedFrame : newLayout.collapsedFrame
        panel.setFrame(frame, display: true)
        hoverPanel.setFrame(newLayout.hoverStripFrame, display: true)
    }

    // MARK: - Frame animation

    /// Manual frame interpolation.
    ///
    /// `NSAnimationContext` silently reverts frame animations for an inactive,
    /// non-activating panel. A 60 Hz task keeps the notch drop smooth even
    /// while Keynote or a browser is the active app.
    private func animatePanel(to target: NSRect, duration: TimeInterval) {
        frameAnimationTask?.cancel()

        let startFrame = panel.frame
        guard startFrame != target, duration > 0 else {
            panel.setFrame(target, display: true)
            return
        }

        let startTime = ProcessInfo.processInfo.systemUptime

        frameAnimationTask = Task { [weak self] in
            while !Task.isCancelled {
                let elapsed = ProcessInfo.processInfo.systemUptime - startTime
                let progress = min(max(elapsed / duration, 0), 1)
                let eased = 1 - pow(1 - progress, 3)

                let frame = NSRect(
                    x: startFrame.origin.x + (target.origin.x - startFrame.origin.x) * CGFloat(eased),
                    y: startFrame.origin.y + (target.origin.y - startFrame.origin.y) * CGFloat(eased),
                    width: startFrame.width + (target.width - startFrame.width) * CGFloat(eased),
                    height: startFrame.height + (target.height - startFrame.height) * CGFloat(eased)
                )
                self?.panel.setFrame(frame, display: true)

                if progress >= 1 {
                    self?.panel.setFrame(target, display: true)
                    return
                }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
        }
    }

    // MARK: - Hover

    func handlePointerEntered() {
        collapseTask?.cancel()

        if settings.clickThrough, isVisible {
            controlsRevealed = true
            applyClickThrough()
        }

        if isVisible, !isExpanded {
            setExpanded(true, animated: true)
        }
    }

    private func handlePointerExited() {
        scheduleCollapseIfOutside()
    }

    private func scheduleCollapseIfOutside() {
        guard isVisible, isExpanded else { return }
        collapseTask?.cancel()

        collapseTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.isVisible, self.isExpanded else { return }
            let mouseLocation = NSEvent.mouseLocation
            guard !self.panel.frame.contains(mouseLocation),
                  !self.hoverPanel.frame.contains(mouseLocation)
            else { return }

            if self.settings.clickThrough {
                self.controlsRevealed = false
                self.applyClickThrough()
            }
            if !self.isPinned {
                self.setExpanded(false, animated: true)
            }
        }
    }

    // MARK: - Window configuration

    private func applyStealth() {
        let sharingType: NSWindow.SharingType = settings.stealthMode ? .none : .readOnly
        panel.sharingType = sharingType
        hoverPanel.sharingType = sharingType
    }

    private func applyClickThrough() {
        guard isVisible else {
            hoverPanel.orderOut(nil)
            panel.ignoresMouseEvents = false
            return
        }

        if settings.clickThrough {
            orderFront(hoverPanel)
            // Pass clicks through until the top-edge strip reveals the controls.
            panel.ignoresMouseEvents = !controlsRevealed
        } else {
            hoverPanel.orderOut(nil)
            panel.ignoresMouseEvents = false
        }
    }

    private func observeScreenChanges() {
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reposition()
            }
        })
    }
}
