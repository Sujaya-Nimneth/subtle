import AppKit
import Combine
import Network
import SubtleCore
import SwiftUI

/// Runs only in the opt-in test bundle. Never use the speaker's library or defaults.
@MainActor
enum LiveChecks {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) { description = message }
    }

    static func launch(_ arguments: [String]) -> Never {
        NSApp.setActivationPolicy(.accessory)
        Task {
            do {
                try await run(arguments)
                print("PASS", arguments.joined(separator: " "))
                exit(0)
            } catch {
                print("FAIL", error)
                exit(1)
            }
        }
        NSApp.run()
        exit(1)
    }

    static func run(_ arguments: [String]) async throws {
        guard Bundle.main.bundleIdentifier == "com.sujaya.subtle.checks" else {
            throw Failure("Use Scripts/check-app.sh live to run the sandboxed test bundle.")
        }
        guard let command = arguments.first else { throw usage }
        let screens = ScreenGeometry.snapshots()
        for screen in screens { print("Display", screen.id, screen.name) }
        guard !screens.isEmpty else { throw Failure("A logged-in desktop session is required.") }
        if arguments == ["preflight"] {
            let monitor = NWPathMonitor()
            defer { monitor.cancel() }
            monitor.start(queue: .main)
            try await Task.sleep(for: .seconds(1))
            print("Network path:", monitor.currentPath.status)
            print("Inputs:", AudioDeviceObserver.inputDevices().count, "• No capture started")
            return
        }
        var settings = AppSettings.default
        settings.clickThrough = true
        settings.mode = .manual
        switch command {
        case "sharing":
            guard (3...4).contains(arguments.count), !arguments[1].isEmpty,
                  ["window", "display"].contains(arguments[2]) else { throw usage }
            if arguments.count == 4 {
                guard let id = UInt32(arguments[3]), screens.contains(where: { $0.id == id }) else { throw usage }
                settings.targetDisplayID = id
            }
        case "focus":
            guard arguments.count == 1 else { throw usage }
            guard screens.count >= 2 else { throw Failure("Connect a second, non-mirrored display.") }
        case "microphones", "offline":
            guard arguments.count <= 2 else { throw usage }
            settings.mode = command == "offline" ? .voiceSync : .vadPace
        default: throw usage
        }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferences = AppSettingsStore(key: "LiveChecks")
        preferences.settings = settings
        let store = ScriptStore(fileURL: directory.appendingPathComponent("scripts.json"))
        let passage = """
        Morning light crosses the valley. A small train passes the old stone bridge.
        Bright clouds move above the forest. We follow the trail down to the river.
        The water is clear and the air is cool. At sunset we return to the village.
        """
        let body = settings.mode == .manual ? "SUBTLE • SHARING TEST • SAMPLE TEXT"
            : Array(repeating: passage, count: 250).joined(separator: "\n")
        store.createScript(title: "Test", body: body)
        let app = AppState(settingsStore: preferences, scriptStore: store)
        app.hotkeys.suspend()
        app.wireSpeech()
        app.applySettings(settings, initial: true)
        app.handleLibraryChange(store.library)
        app.overlayController.setRootView(AnyView(NotchOverlayView(appState: app, controller: app.overlayController)))
        defer {
            app.hideOverlay()
            app.shutdown()
            UserDefaults.standard.removeObject(forKey: "LiveChecks")
        }
        switch command {
        case "sharing":
            try await sharing(app, client: arguments[1], mode: arguments[2])
        case "focus":
            try await focus(app, displays: screens)
        default:
            let duration = arguments.count == 2 ? Int(arguments[1]) : 600
            guard let duration, (120...3600).contains(duration) else { throw usage }
            try await audio(app, seconds: duration)
        }
    }

    static let usage = Failure("""
    Scripts/check-app.sh live preflight | focus | microphones [seconds] | offline [seconds] |
        sharing "client name" display|window [display ID]  (audio duration 120–3600 seconds)
    """)

    static func answer(_ question: String) async throws -> String {
        print(question)
        fflush(stdout)
        guard let response = await Task.detached(operation: { readLine() }).value else {
            throw Failure("Observation missing.")
        }
        return response.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func verifyPanels(_ app: AppState, display: UInt32) throws {
        let window = app.overlayController
        guard app.isPresenting, window.isExpanded, window.isPinned,
              let screen = NSScreen.screens.first(where: { ScreenGeometry.displayID(for: $0) == display }) else {
            throw Failure("Presentation or selected display lost.")
        }
        for panel in [window.panel, window.hoverPanel] as [NSPanel] {
            guard panel.isVisible, panel.isOnActiveSpace, !panel.isKeyWindow, !panel.isMainWindow,
                  panel.sharingType == (app.settings.stealthMode ? .none : .readOnly),
                  abs(panel.frame.midX - screen.frame.midX) <= 1,
                  abs(panel.frame.maxY - screen.frame.maxY) <= 1 else {
                throw Failure("Panel visibility, focus, placement or sharing policy changed on display \(display).")
            }
        }
    }

    enum SharingResult {
        case exposed, inconclusive, hidden, isolatedWindow

        // Two stealth observations bracket the unprotected control. Single-window
        // capture may legitimately exclude every other window in all three phases.
        static func evaluate(visible: [Bool], windowOnly: Bool) -> Self {
            guard visible.count == 3 else { return .inconclusive }
            if visible[0] || visible[2] { return .exposed }
            if visible[1] { return .hidden }
            return windowOnly ? .isolatedWindow : .inconclusive
        }
    }

    static func sharing(_ app: AppState, client: String, mode: String) async throws {
        guard let screen = ScreenGeometry.preferredScreen(targetDisplayID: app.settings.targetDisplayID)
        else { throw Failure("No display available.") }
        let id = ScreenGeometry.displayID(for: screen)
        print("Use a test meeting and harmless content on display \(id). Check the remote view, including hover controls.")
        app.startPresentation()
        await app.startTask?.value
        var observed: [Bool] = []
        for stealth in [true, false, true] {
            var settings = app.settings
            settings.stealthMode = stealth
            app.applySettings(settings, initial: false)
            try await Task.sleep(for: .seconds(1))
            try verifyPanels(app, display: id)
            let response = try await answer("""
            \(client) \(mode), stealth \(stealth ? "ON" : "OFF"). Verify slides remotely and sample text locally.
            Move over the top edge. Is any overlay visible remotely? Enter visible, hidden or unsure.
            """)
            guard ["visible", "hidden"].contains(response) else { throw Failure("Inconclusive remote observation.") }
            try verifyPanels(app, display: id)
            observed.append(response == "visible")
            print("\(client) \(mode) stealth=\(stealth) remote=\(response)")
        }
        switch SharingResult.evaluate(visible: observed, windowOnly: mode == "window") {
        case .exposed: throw Failure("Overlay exposed. Avoid sharing this mode.")
        case .inconclusive: throw Failure("Display control invisible. Verify capture target.")
        case .isolatedWindow: print("Window isolation hid both states. Stealth effect unconfirmed.")
        case .hidden: print("Overlay visible only with stealth off.")
        }
    }

    static func focus(_ app: AppState, displays: [ScreenSnapshot]) async throws {
        print("Switch to full-screen slides within 10 seconds. Keep presenting while the overlay moves.")
        try await Task.sleep(for: .seconds(10))
        let workspace = NSWorkspace.shared
        guard let owner = workspace.frontmostApplication, owner != NSRunningApplication.current else {
            throw Failure("No external presentation in focus.")
        }
        print("Tracking", owner.localizedName ?? "presentation")
        var lostFocus = false
        let observation = workspace.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { notice in
                if let active = notice.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                   active.processIdentifier != owner.processIdentifier { lostFocus = true }
            }
        defer { observation.cancel() }
        app.startPresentation()
        await app.startTask?.value
        app.nudge(by: 1)
        for screen in displays + displays.prefix(1) {
            var settings = app.settings
            settings.targetDisplayID = screen.id
            app.applySettings(settings, initial: false)
            for _ in 0..<30 {
                try await Task.sleep(for: .milliseconds(100))
                guard !lostFocus, workspace.frontmostApplication == owner, app.cursorIndex == 1 else {
                    throw Failure("Focus or reading position changed on display \(screen.id).")
                }
                try verifyPanels(app, display: screen.id)
            }
        }
        observation.cancel()
        guard try await answer("Were slides full-screen, keyboard navigation working and text visible on each display? yes/no") == "yes"
        else { throw Failure("Full-screen visibility and navigation unconfirmed.") }
    }

    static func audio(_ app: AppState, seconds: Int) async throws {
        let offline = app.settings.mode == .voiceSync
        let engine = app.speechEngine
        let capture = engine.capture
        let monitor = NWPathMonitor()
        defer { monitor.cancel() }
        var disconnected: Bool?
        if offline {
            print("Disconnect all networks and read the sample continuously in English.")
            monitor.pathUpdateHandler = { path in
                MainActor.assumeIsolated { disconnected = (disconnected ?? true) && path.status == .unsatisfied }
            }
            monitor.start(queue: .main)
            try await Task.sleep(for: .seconds(1))
            guard disconnected == true else { throw Failure("An offline network path is required.") }
        } else {
            print("Speak continuously. Physically replace the default microphone at least three times.")
            print("Wait for each recovery before switching again. Keep a fallback input connected.")
        }
        var handoffs = 0
        let observation = engine.$status.sink { if $0 == .rollingOver { handoffs += 1 } }
        defer { observation.cancel() }
        app.startPresentation()
        await app.startTask?.value
        guard app.isPresenting, capture.isRunning, let input = AudioDeviceObserver.defaultInputDevice()
        else { throw Failure("Audio startup failed. \(app.statusMessage)") }
        let clock = ContinuousClock()
        let start = clock.now
        var lastProgress = start
        var lastCursor = app.cursorIndex
        var lastBuffer = start
        let levels = capture.$level.dropFirst().sink { _ in lastBuffer = clock.now }
        defer { levels.cancel() }
        let initialInputs = Set(AudioDeviceObserver.inputDevices().map(\.id))
        var changedInputs = false
        var route = input.id
        var recovered = 0
        var pending: (time: ContinuousClock.Instant, cursor: Int)?
        var nextReport = 30
        while clock.now - start < .seconds(seconds) {
            try await Task.sleep(for: .milliseconds(500))
            let now = clock.now
            guard app.isPresenting, capture.isRunning, app.activity.isActive,
                  app.cursorIndex >= lastCursor else { throw Failure("Playback interrupted. \(app.statusMessage)") }
            guard now - lastBuffer < .seconds(5) else { throw Failure("Microphone stopped supplying levels.") }
            if app.cursorIndex > lastCursor { lastProgress = now }
            guard now - lastProgress < .seconds(20) else { throw Failure("No cursor progress for 20 seconds.") }
            lastCursor = app.cursorIndex
            if offline {
                guard disconnected == true, engine.isOnDeviceAvailable, engine.status.isListening
                else { throw Failure("Lost offline recognition or a network path became available.") }
            } else if let device = AudioDeviceObserver.defaultInputDevice() {
                if Set(AudioDeviceObserver.inputDevices().map(\.id)) != initialInputs { changedInputs = true }
                if device.id != route {
                    route = device.id
                    pending = (now, lastCursor)
                }
                if let change = pending, now - change.time >= .seconds(2),
                   lastBuffer > change.time, capture.inputDeviceName == device.name,
                   capture.isSpeaking, lastCursor > change.cursor {
                    recovered += 1
                    pending = nil
                    print("Recovered after input change", recovered)
                }
            }
            if now - start >= .seconds(nextReport) {
                print("\(nextReport)s • cursor \(lastCursor) • rollovers \(handoffs) • input recoveries \(recovered)")
                nextReport += 30
            }
        }
        if offline {
            guard handoffs >= 2 else { throw Failure("Fewer than two speech handoffs.") }
        } else {
            guard changedInputs else { throw Failure("No physical input was added or removed.") }
            guard recovered >= 3, pending == nil else { throw Failure("Need three confirmed input recoveries.") }
        }
    }
}
