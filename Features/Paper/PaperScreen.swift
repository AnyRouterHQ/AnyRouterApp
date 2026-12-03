import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The three ways to look at a read page.
enum PaperViewMode: String, CaseIterable, Identifiable {
    case page, markdown, photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .page: "Page"
        case .markdown: "Markdown"
        case .photo: "Photo"
        }
    }
}

/// Sheet wrapper for "Read text" in the chat: Paper on its device reader, in its own navigation stack with a Close button.
struct PaperSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PaperScreen(readsOnDevice: true)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                }
        }
    }
}

/// A page of notes, a worksheet or a paper, scanned and written out again as clean text, tables and formulas.
struct PaperScreen: View {
    /// Opened from "Read text": this visit reads on the device until the person picks a model.
    var readsOnDevice = false
    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(ShellModel.self) private var shell
    @State private var session = PaperSession()
    @State private var mode = PaperViewMode.page
    @State private var showsPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showsFiles = false
    @State private var showsScanner = false
    @State private var showsModelPicker = false
    /// Pages waiting for the one-time OK before a cloud model gets them (`CloudConsentLogic`).
    @State private var waiting: PaperSource?
    @State private var isReady = false

    var body: some View {
        @Bindable var model = session
        Form {
            sourceSection
            readerSection
            if let message = session.errorMessage {
                Section { ErrorLabel(message) }
            }
            if session.hasPage {
                pageSection(text: $model.markdown)
                actionsSection
            }
        }
        .navigationTitle("Paper")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.reader == .model {
                ToolbarItem(placement: .topBarTrailing) { modelPill }
            }
            if session.hasPage {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: session.markdown).accessibilityIdentifier("paper.share")
                }
            }
        }
        .bottomActionBar(id: "paper.scan", isEnabled: canScan, action: scan) {
            Label("Scan Page", systemImage: "doc.viewfinder")
        } accessory: {
            EmptyView()
        }
        .sheet(isPresented: $showsModelPicker, onDismiss: { shell.openHubAfterPickerDismissed() }) {
            ModelPickerSheet(currentID: session.resolvedModel?.id, requirement: PaperLogic.requirement) { session.choose($0) }
        }
        .photosPicker(isPresented: $showsPhotos, selection: $photoItems, maxSelectionCount: PaperLogic.maxPages, matching: .images)
        .onChange(of: photoItems) { _, items in loadPhotos(items) }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.pdf, .image]) { result in
            switch result {
            case .success(let url):
                if let source = session.source(file: url) { read(source) }
            case .failure(let error):
                session.errorMessage = error.localizedDescription
            }
        }
        .fullScreenCover(isPresented: $showsScanner) {
            // The system document camera outlines the page live, takes the photo when the page is steady and
            // straightens it, which is the whole capture this app needs.
            DocumentScanner(
                onScan: { pages in read(.images(pages, name: "Scan")) },
                onFailure: { session.errorMessage = $0 })
                .ignoresSafeArea()
        }
        .alert(CloudConsentLogic.title, isPresented: isWaiting, presenting: waiting) { source in
            Button(CloudConsentLogic.allowTitle) {
                settings.cloudSharingAccepted = true
                Task { await session.load(source) }
            }
            .accessibilityIdentifier("paper.consent.allow")
            Button("Read on This Device") {
                session.use(.device)
                Task { await session.load(source) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(CloudConsentLogic.message)
        }
        .task {
            session.models = app.models
            session.cloudAccepted = { [settings] in settings.cloudSharingAccepted }
            if DemoData.isEnabled {
                session.deviceReader = PaperDemoReader()
                session.askModel = { _, _ in PaperDemoPage.reply }
            } else {
                let reader = PaperModelReader(registry: app.registry)
                session.askModel = { try await reader.read($0, model: $1) }
            }
            guard !isReady else { return }
            isReady = true
            if readsOnDevice { session.readOnDeviceThisVisit() }
            // Photos the chat already had in hand: the copied image, or photos shared from another app.
            let seed = shell.takePaperSeed()
            if !seed.isEmpty { read(.images(seed, name: PaperLogic.photosName(count: seed.count))) }
        }
    }

    // MARK: Sections

    private var sourceSection: some View {
        Section {
            Menu {
                Button("Photos", systemImage: "photo") { showsPhotos = true }
                    .accessibilityIdentifier("paper.photos")
                Button("Files", systemImage: "folder") { showsFiles = true }
                    .accessibilityIdentifier("paper.files")
            } label: {
                Label("Choose a Photo or PDF", systemImage: "doc.badge.plus")
            }
            .accessibilityIdentifier("paper.source")
            if case .reading(let page, let total) = session.phase {
                ProgressView(PaperLogic.progress(page: page, of: total))
            } else if !session.hasPage {
                Text("Point the camera at a page of notes, a worksheet or a paper. The camera finds the edge of the page and takes the photo by itself. The page is then written out again as clean text, tables and formulas.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var readerSection: some View {
        Section {
            Picker("Read with", selection: Binding(get: { session.reader }, set: { session.use($0) })) {
                ForEach(PaperReader.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("paper.reader")
            if session.canReadAgain {
                Button("Read Again", systemImage: "arrow.clockwise") { readAgain() }
                    .accessibilityIdentifier("paper.read-again")
            }
        } footer: {
            Text(PaperLogic.note(reader: session.reader, model: session.resolvedModel))
        }
    }

    private func pageSection(text: Binding<String>) -> some View {
        Section {
            Picker("View", selection: $mode) {
                ForEach(PaperViewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("paper.mode")
            switch mode {
            case .page:
                PaperPageView(markdown: session.markdown)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("paper.page")
            case .markdown:
                TextEditor(text: text)
                    .font(.body.monospaced())
                    .frame(minHeight: 320)
                    .accessibilityIdentifier("paper.text")
            case .photo:
                if session.previews.isEmpty {
                    Text("This document has no photo: its own text was used.").foregroundStyle(.secondary)
                }
                ForEach(Array(session.previews.enumerated()), id: \.offset) { index, image in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel("Scanned page \(index + 1)")
                }
            }
        } header: {
            Text(session.sourceName ?? "Page")
        } footer: {
            if let note = session.note { Text(note) }
        }
    }

    private var actionsSection: some View {
        Section {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = session.markdown }
                .accessibilityIdentifier("paper.copy")
            Menu {
                Button("New Chat", systemImage: "bubble.left") { send(preset: nil) }
                    .accessibilityIdentifier("paper.send.chat")
                Button("Translate", systemImage: "character.bubble") { send(preset: InboundPreset.translate) }
                    .accessibilityIdentifier("paper.send.translate")
                Button("Summarize", systemImage: "text.alignleft") { send(preset: InboundPreset.summarize) }
                    .accessibilityIdentifier("paper.send.summarize")
                Button("Split This Bill", systemImage: "person.2") { send(preset: "split-bill") }
                    .accessibilityIdentifier("paper.send.split-bill")
            } label: {
                Label("Send to Chat", systemImage: "paperplane")
            }
            .accessibilityIdentifier("paper.send")
        }
    }

    // MARK: Controls

    /// The model as the chat header shows it. It opens the picker, which lists only models that read images.
    private var modelPill: some View {
        let model = session.resolvedModel
        return ModelTitle(
            name: model?.shortName, isLoading: app.models.isLoading, brand: model.map(ModelBrand.resolve(_:)),
            identifier: "paper.model"
        ) { showsModelPicker = true }
    }

    private var isWaiting: Binding<Bool> {
        Binding(get: { waiting != nil }, set: { if !$0 { waiting = nil } })
    }

    private var canScan: Bool {
        !session.isReading && (DemoData.isEnabled || DocumentScanner.isAvailable)
    }

    // MARK: Actions

    private func scan() {
        // The Simulator has no camera, so a demo run scans the sample page.
        if DemoData.isEnabled {
            read(.images([PaperDemoPage.image()], name: PaperDemoPage.name))
        } else {
            showsScanner = true
        }
    }

    /// Reads the pages, after the one-time OK when they would go to a cloud model.
    private func read(_ source: PaperSource) {
        if case .askFirst = session.plan {
            waiting = source
        } else {
            Task { await session.load(source) }
        }
    }

    private func readAgain() {
        if let source = session.source { read(source) }
    }

    private func send(preset: String?) {
        shell.start(PaperLogic.chatRequest(markdown: session.markdown, presetID: preset))
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photoItems = []
        Task {
            var images: [Data] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) { images.append(data) }
            }
            read(.images(images, name: PaperLogic.photosName(count: images.count)))
        }
    }
}
