import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SubtleCore

/// Local editor state, kept outside the view so it survives SwiftUI re-renders.
@MainActor
final class ScriptEditorModel: ObservableObject {

    @Published var draftTitle = ""
    @Published var draftBody = ""
    @Published var loadedID: UUID?
    @Published var isImporting = false
    @Published var importError: String?
    @Published var showDeleteConfirmation = false

    let store: ScriptStore
    private var saveTask: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?
    private var flushObserver: NSObjectProtocol?

    init(store: ScriptStore) {
        self.store = store

        // Both notifications are posted on the main thread. Deliver
        // synchronously (queue: nil) so the draft is committed before
        // AppState persists and the process exits.
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveNow()
            }
        }

        flushObserver = NotificationCenter.default.addObserver(
            forName: .flushScriptEditorDraft,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveNow()
            }
        }
    }

    deinit {
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
        if let flushObserver {
            NotificationCenter.default.removeObserver(flushObserver)
        }
    }

    /// Cached measurements so SwiftUI re-renders never re-tokenize a script.
    private var draftStatisticsCache: (body: String, statistics: ScriptStatistics)?
    private var libraryStatisticsCache: [UUID: (body: String, statistics: ScriptStatistics)] = [:]

    var draftStatistics: ScriptStatistics {
        if let cache = draftStatisticsCache, cache.body == draftBody {
            return cache.statistics
        }
        let statistics = ScriptStatistics.measure(draftBody)
        draftStatisticsCache = (draftBody, statistics)
        return statistics
    }

    func statistics(for script: Script) -> ScriptStatistics {
        if let cache = libraryStatisticsCache[script.id], cache.body == script.body {
            return cache.statistics
        }
        let statistics = ScriptStatistics.measure(script.body)
        libraryStatisticsCache[script.id] = (script.body, statistics)
        return statistics
    }

    func loadDraft() {
        saveTask?.cancel()
        saveTask = nil

        guard let script = store.selectedScript else {
            clearDraft()
            return
        }

        loadedID = script.id
        draftTitle = script.title
        draftBody = script.body
    }

    func clearDraft() {
        loadedID = nil
        draftTitle = ""
        draftBody = ""
    }

    func scheduleSave() {
        saveTask?.cancel()
        guard let id = loadedID else { return }

        let title = draftTitle
        let body = draftBody
        let store = self.store

        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            store.updateScript(id: id, title: title, body: body)
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard let id = loadedID else { return }
        store.updateScript(id: id, title: draftTitle, body: draftBody)
    }
}

struct ScriptEditorView: View {

    @ObservedObject var appState: AppState
    @ObservedObject var store: ScriptStore
    @StateObject private var model: ScriptEditorModel

    init(appState: AppState, store: ScriptStore) {
        _appState = ObservedObject(wrappedValue: appState)
        _store = ObservedObject(wrappedValue: store)
        _model = StateObject(wrappedValue: ScriptEditorModel(store: store))
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
        } detail: {
            editor
        }
        .onAppear {
            model.loadDraft()
        }
        .onChange(of: store.selectedScriptID) { _, _ in
            model.loadDraft()
        }
        .onDisappear {
            model.saveNow()
        }
        .fileImporter(
            isPresented: $model.isImporting,
            allowedContentTypes: importTypes,
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert(
            "Import failed",
            isPresented: Binding(
                get: { model.importError != nil },
                set: { if !$0 { model.importError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.importError = nil }
        } message: {
            Text(model.importError ?? "")
        }
        .confirmationDialog(
            "Delete “\(store.selectedScript?.displayTitle ?? "script")”?",
            isPresented: $model.showDeleteConfirmation
        ) {
            Button("Delete", role: .destructive) {
                if let id = store.selectedScriptID {
                    deleteScript(id: id)
                }
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: Binding<UUID?>(
            get: { store.selectedScriptID },
            set: { newValue in
                model.saveNow()
                appState.selectScript(newValue)
            }
        )) {
            ForEach(store.scripts) { script in
                let statistics = model.statistics(for: script)
                VStack(alignment: .leading, spacing: 2) {
                    Text(script.displayTitle)
                        .lineLimit(1)

                    Text("\(statistics.wordCount) words · \(statistics.estimatedDurationString(wordsPerMinute: appState.settings.wordsPerMinute))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(script.id)
                .contextMenu {
                    Button("Duplicate") {
                        duplicateScript(id: script.id)
                    }
                    Button("Delete", role: .destructive) {
                        deleteScript(id: script.id)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    newScript()
                } label: {
                    Label("New Script", systemImage: "plus")
                }
                .help("New script")

                Button {
                    model.isImporting = true
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                .help("Import a .txt or .md file")

                Button {
                    model.showDeleteConfirmation = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .help("Delete the selected script")
                .disabled(store.selectedScriptID == nil)
            }
        }
    }

    // MARK: - Editor

    @ViewBuilder
    private var editor: some View {
        if model.loadedID != nil {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Title", text: $model.draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .padding(.horizontal, 22)
                    .padding(.top, 18)
                    .padding(.bottom, 10)
                    .onChange(of: model.draftTitle) { _, _ in
                        model.scheduleSave()
                    }

                TextEditor(text: $model.draftBody)
                    .font(.system(size: 14, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 16)
                    .onChange(of: model.draftBody) { _, _ in
                        model.scheduleSave()
                    }

                Divider()
                footer
            }
        } else {
            ContentUnavailableView(
                "No script selected",
                systemImage: "doc.text",
                description: Text("Create a new script or import a .txt / .md file.")
            )
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("\(model.draftStatistics.wordCount) words")
            Text("·")
            Text(model.draftStatistics.estimatedDurationString(wordsPerMinute: appState.settings.wordsPerMinute))

            if let error = store.lastError {
                Text(error)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }

            Spacer()

            Button("Present") {
                model.saveNow()
                appState.presentCurrentScript()
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.draftBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    // MARK: - Actions

    private var importTypes: [UTType] {
        var types: [UTType] = [.plainText]
        if let markdown = UTType(filenameExtension: "md") {
            types.append(markdown)
        }
        return types
    }

    private func newScript() {
        model.saveNow()
        let script = store.createScript(title: "Untitled", body: "")
        appState.selectScript(script.id)
    }

    private func duplicateScript(id: UUID) {
        model.saveNow()
        if let copy = store.duplicateScript(id: id) {
            appState.selectScript(copy.id)
        }
    }

    private func deleteScript(id: UUID) {
        if model.loadedID == id {
            model.clearDraft()
        }
        store.deleteScript(id: id)
        // Sync selection even when the last script was deleted (nil).
        appState.selectScript(store.selectedScriptID)
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }

            // The pending draft belongs to the outgoing selection; commit it
            // before the import switches selection and reloads the editor.
            model.saveNow()

            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let script = try store.importScript(from: url)
                appState.selectScript(script.id)
            } catch {
                model.importError = error.localizedDescription
            }

        case .failure(let error):
            model.importError = error.localizedDescription
        }
    }
}
