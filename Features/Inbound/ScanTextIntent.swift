import AppIntents
import UniformTypeIdentifiers

/// Reads the text and tables in an image on this device and answers with them, without opening the app. Nothing leaves
/// the device: it is the device reader of the Paper app.
struct ScanTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Text from Image"
    static let description = IntentDescription("Read the text in a photo or screenshot, on this device, and get it back as text.")

    @Parameter(title: "Image", supportedContentTypes: [.image])
    var image: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Read text from \(\.$image)")
    }

    init() {}

    init(image: IntentFile) {
        self.image = image
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let text = try await PaperLogic.read(image.data, with: VisionTextReader())
        return .result(value: text)
    }
}
