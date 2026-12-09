import AppKit
import Combine
import QuartzCore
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

    private let panel: NotchPanel
    private let hoverPanel: HoverStripPanel
    private let container: HoverTrackingView
    private let hoverContainer: HoverTrackingView
    private let hostingView: NSHostingView<AnyView>

    private var settings: AppSettings
    private var collapseTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    public init(settings: AppSettings) {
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
        panel.orderFrontRegardless()
        if settings.clickThrough {
            hoverPanel.orderFrontRegardless()
        }
        setExpanded(expanded, animated: animated)
        applyClickThrough()
    }

    public func hide() {
        collapseTask?.cancel()
        isExpanded = false
        isVisible = false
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
            NSAnimationContext.runAnimationGroup { context in
                context.duration = expanded ? 0.30 : 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }

        applyClickThrough()
    }

    // MARK: - Geometry

    public func reposition() {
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

    // MARK: - Hover

    private func handlePointerEntered() {
        collapseTask?.cancel()
        if isVisible, !isExpanded {
            setExpanded(true, animated: true)
        }
    }

    private func handlePointerExited() {
        scheduleCollapseIfOutside()
    }

    private func scheduleCollapseIfOutside() {
        guard isVisible, isExpanded, !isPinned else { return }
        collapseTask?.cancel()

        collapseTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.isVisible, self.isExpanded, !self.isPinned else { return }
            if !self.panel.frame.contains(NSEvent.mouseLocation) {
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
            hoverPanel.orderFrontRegardless()
            panel.ignoresMouseEvents = !isExpanded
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
