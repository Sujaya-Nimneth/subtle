import SwiftUI
import SubtleCore

/// The teleprompter that lives inside the notch.
struct NotchOverlayView: View {

    @ObservedObject var appState: AppState
    @ObservedObject var controller: NotchWindowController

    private var settings: AppSettings { appState.settings }

    private var controlsVisible: Bool {
        !settings.clickThrough || controller.controlsRevealed
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                background

                if controller.isExpanded {
                    content(width: proxy.size.width, height: proxy.size.height)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: controller.isExpanded)
    }

    // MARK: - Background

    private var background: some View {
        let radius = controller.layout?.cornerRadius ?? 18
        return UnevenRoundedRectangle(
            topLeadingRadius: 0,
            bottomLeadingRadius: radius,
            bottomTrailingRadius: radius,
            topTrailingRadius: 0,
            style: .continuous
        )
        .fill(Color.black.opacity(settings.backgroundOpacity))
        .overlay {
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: radius,
                bottomTrailingRadius: radius,
                topTrailingRadius: 0,
                style: .continuous
            )
            .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
    }

    // MARK: - Content

    private func content(width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 18)
                    .padding(.top, (controller.layout?.contentTopInset ?? 32) + 6)
                    .padding(.bottom, 6)

                scriptArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 12)
            }
            .frame(width: width, height: height, alignment: .top)

            progressBar
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
        }
        .frame(width: width, height: height, alignment: .top)
        .transition(.opacity)
    }

    private var header: some View {
        HStack(spacing: 9) {
            // The status dot stays visible when click-through fades the
            // controls, so the presentation state is always readable.
            StatusDot(color: statusColor)

            Text(appState.statusMessage)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            HStack(spacing: 9) {
                controlButton(
                    appState.isPresenting ? "pause.fill" : "play.fill",
                    help: appState.isPresenting ? "Pause listening" : "Start listening"
                ) {
                    appState.togglePresentation()
                }

                controlButton("arrow.counterclockwise", help: "Reset to top") {
                    appState.resetToTop()
                }

                controlButton(modeSymbol, help: "Mode: \(settings.mode.displayName)") {
                    appState.cycleMode()
                }

                controlButton("gearshape", help: "Settings") {
                    appState.showSettings()
                }

                controlButton("xmark", help: "Hide teleprompter") {
                    appState.hideOverlay()
                }
            }
            .opacity(controlsVisible ? 1 : 0.15)
        }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.08))

                Capsule()
                    .fill(Color.accentColor.opacity(0.7))
                    .frame(
                        width: max(0, min(1, appState.progress)) * proxy.size.width
                    )
            }
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .animation(.linear(duration: 0.15), value: appState.progress)
    }

    private func controlButton(
        _ systemName: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.72))
        .background(Circle().fill(Color.white.opacity(0.07)))
        .help(help)
    }

    // MARK: - Script

    private var scriptArea: some View {
        GeometryReader { geometry in
            if let script = appState.tokenizedScript, !script.isEmpty {
                ZStack(alignment: .top) {
                    ScriptTextView(
                        script: script,
                        cursorIndex: appState.cursorIndex,
                        fontSize: settings.fontSize,
                        lineHeightMultiple: settings.lineHeightMultiple,
                        textColorHex: settings.textColorHex,
                        columnWidth: settings.columnWidth,
                        smoothness: settings.scrollSmoothness,
                        focalLineFraction: settings.focalLineFraction,
                        availableWidth: geometry.size.width,
                        availableHeight: geometry.size.height,
                        onTokenTap: settings.clickThrough ? nil : { index in
                            appState.jumpToToken(at: index)
                        },
                        onScrollNudge: { steps in
                            appState.handleScrollNudge(steps)
                        }
                    )
                    .scaleEffect(
                        x: settings.mirrorMode ? -1 : 1,
                        y: 1,
                        anchor: .center
                    )

                    if settings.showFocalLine {
                        focalLine(in: geometry.size)
                    }

                    if appState.alignmentState == .finished {
                        completionOverlay
                    }
                }
            } else {
                emptyState
            }
        }
    }

    private func focalLine(in size: CGSize) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
                .frame(height: max(0, size.height * settings.focalLineFraction - 0.5))

            LinearGradient(
                colors: [.clear, .white.opacity(0.18), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 1)

            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .allowsHitTesting(false)
    }

    private var completionOverlay: some View {
        VStack(spacing: 8) {
            Text("Script complete")
                .font(.system(size: 13, weight: .semibold, design: .rounded))

            Button("Back to top") {
                appState.resetToTop()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text")
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.4))

            Text("No script selected")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))

            Button("Open Script Library") {
                appState.showEditor()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - State

    private var statusColor: Color {
        switch appState.statusKind {
        case .active: return .green
        case .holding: return .orange
        case .complete: return .blue
        case .error: return .red
        case .idle: return .white.opacity(0.3)
        }
    }

    private var modeSymbol: String {
        switch settings.mode {
        case .voiceSync: return "waveform"
        case .vadPace: return "mic"
        case .fixedWPM: return "timer"
        case .manual: return "hand.draw"
        }
    }
}
