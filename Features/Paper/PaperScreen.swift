import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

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

struct PaperScreen: View {
    var readsOnDevice = false
    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(ShellModel.self) private var shell
    @Environment(\.modelContext) private var context
    @State private var session = PaperSession()
    @State private var mode = PaperViewMode.page
    @State private var showsPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showsFiles = false
    @State private var showsScanner = false
    @State private var showsCamera = false
    /// The page text that was last saved as an artifact: the row says so until the page changes.
    @State private var savedText: String?
    @State private var showsModelPicker = false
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
        .fullScreenCover(isPresented: $showsCamera) {
            CameraCaptureView(limit: 1, scansPages: true) { photos in
                if !photos.isEmpty { read(.images(photos, name: "Scan")) }
            }
        }
        .fullScreenCover(isPresented: $showsScanner) {
            // The system document camera: several pages in one go, each straightened.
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
            let seed = shell.takePaperSeed()
            if !seed.isEmpty { read(.images(seed, name: PaperLogic.photosName(count: seed.count))) }
        }
    }

    private var sourceSection: some View {
        Section {
            Menu {
                Button("Photos", systemImage: "photo") { showsPhotos = true }
                    .accessibilityIdentifier("paper.photos")
                Button("Files", systemImage: "folder") { showsFiles = true }
                    .accessibilityIdentifier("paper.files")
                Button("Document Scanner", systemImage: "doc.viewfinder") { showsScanner = true }
                    .disabled(!DocumentScanner.isAvailable)
                    .accessibilityIdentifier("paper.scanner")
            } label: {
                row("Choose a Photo, PDF or Scanner", "doc.badge.plus")
            }
            .accessibilityIdentifier("paper.source")
            if case .reading(let page, let total) = session.phase {
                ProgressView(PaperLogic.progress(page: page, of: total))
            } else if !session.hasPage {
                Text("Point the camera at a page of notes, a worksheet or a paper. The camera outlines the page and takes the photo by itself once the page is held still. The page is then written out again as clean text, tables and formulas.")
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
                Button { readAgain() } label: { row("Read Again", "arrow.clockwise") }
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
            Button { UIPasteboard.general.string = session.markdown } label: { row("Copy", "doc.on.doc") }
                .accessibilityIdentifier("paper.copy")
            Button { saveArtifact() } label: {
                row(isSaved ? "Saved to Artifacts" : "Save as Artifact", isSaved ? "checkmark" : "square.and.arrow.down")
            }
            .disabled(isSaved)
            .accessibilityIdentifier("paper.save")
            ShareLink(item: PaperPDF(markdown: session.markdown, title: pageTitle), preview: SharePreview(pageTitle)) {
                row("Export PDF", "doc.richtext")
            }
            .accessibilityIdentifier("paper.pdf")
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
                row("Send to Chat", "paperplane")
            }
            .accessibilityIdentifier("paper.send")
        }
    }

    /// A row's label with its symbol left out of the accessibility element. With the symbol in, the element takes the
    /// symbol's larger font and the audit reads the title as clipped (verify-ui 47245666224).
    private func row(_ title: String, _ symbol: String) -> some View {
        Label { Text(title) } icon: { Image(systemName: symbol).accessibilityHidden(true) }
    }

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
        !session.isReading && (DemoData.isEnabled || AVCameraController.isAvailable)
    }

    private var pageTitle: String {
        PaperLogic.title(markdown: session.markdown, sourceName: session.sourceName)
    }

    private var isSaved: Bool { savedText == session.markdown }

    private func scan() {
        // The Simulator has no camera, so a demo run scans the sample page.
        if DemoData.isEnabled {
            read(.images([PaperDemoPage.image()], name: PaperDemoPage.name))
        } else {
            showsCamera = true
        }
    }

    private func saveArtifact() {
        do {
            try ArtifactStore(context: context).save(title: pageTitle, entryPath: PaperLogic.artifactPath, text: session.markdown)
            savedText = session.markdown
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }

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
