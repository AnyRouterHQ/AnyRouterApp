import Foundation
import Testing
@testable import AnyRouter

/// The sizes added to catalog/dev-models.json on 2026-12-12. The file is read from the repo, so a schema break or an edit
/// that drops a pinned fact fails here, on the macOS build, and not only in the catalog check on Ubuntu.
struct DevCatalogSizesTests {
    private struct Expected {
        var id: String
        var family: String
        var bytes: Int64
        var license: String
    }

    private static let added: [Expected] = [
        Expected(id: "gguf/ibm-granite/granite-4.2-3b-GGUF/granite-4.2-3b-Q4_K_M.gguf", family: "granite-4-2", bytes: 2_244_011_552, license: "apache-2.0"),
        Expected(id: "gguf/ibm-granite/granite-4.2-8b-GGUF/granite-4.2-8b-Q4_K_M.gguf", family: "granite-4-2", bytes: 5_347_917_952, license: "apache-2.0"),
        Expected(id: "gguf/Nanbeige/Nanbeige4.3-3B-GGUF/Nanbeige4.3-3B-Q4_K_M.gguf", family: "nanbeige-4-3", bytes: 2_793_675_360, license: "apache-2.0"),
        Expected(id: "gguf/google/gemma-4-12B-it-qat-q4_0-gguf/gemma-4-12b-it-qat-q4_0.gguf", family: "gemma-4", bytes: 6_975_879_296, license: "apache-2.0"),
        Expected(id: "gguf/LiquidAI/LFM2.5-8B-A1B-GGUF/LFM2.5-8B-A1B-Q4_K_M.gguf", family: "lfm-2-5", bytes: 5_155_564_768, license: "other"),
        Expected(id: "mlx/LiquidAI/LFM3-1.7B-MLX-4bit", family: "lfm-3", bytes: 991_059_565, license: "other"),
        Expected(id: "mlx/mlx-community/Qwen3.5-2B-4bit", family: "qwen-3-5", bytes: 1_749_079_691, license: "apache-2.0"),
        Expected(id: "mlx/mlx-community/Qwen3.5-4B-MLX-4bit", family: "qwen-3-5", bytes: 3_061_129_077, license: "apache-2.0"),
    ]

    private func developmentModels() throws -> [CatalogEntry] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("catalog/dev-models.json"))
        return try CatalogDocument.decode(data).models
    }

    @Test func everyAddedSizeKeepsItsPinnedFacts() throws {
        let models = try developmentModels()
        for expected in Self.added {
            let entry = try #require(models.first { $0.id == expected.id }, "missing \(expected.id)")
            #expect(entry.familyID == expected.family, "\(expected.id)")
            #expect(entry.sizeBytes == expected.bytes, "\(expected.id)")
            #expect(entry.license == expected.license, "\(expected.id)")
            #expect(entry.revision?.count == 40, "\(expected.id) is not pinned to a commit")
            #expect(entry.status == .current, "\(expected.id)")
            if entry.format == .gguf {
                #expect(entry.sha256?.count == 64, "\(expected.id) has no sha256")
            }
        }
    }

    @Test func idsStayUniqueSoOneSizeNeverShadowsAnother() throws {
        let ids = try developmentModels().map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func gemmaTwelveBTakesPhotosThroughItsOwnProjector() throws {
        let entry = try #require(try developmentModels().first { $0.id == Self.added[3].id })
        #expect(entry.vision?.mmprojFile == "mmproj-gemma-4-12b-it-qat-q4_0.gguf")
        #expect(entry.vision?.mmprojSize == 175_115_616)
        #expect(entry.vision?.isOptional != true)
    }

    @Test func nanbeigeUsesTheSamplingItsPublisherRecommends() throws {
        let entry = try #require(try developmentModels().first { $0.id == Self.added[2].id })
        #expect(entry.sampling?.temperature == 0.6)
        #expect(entry.sampling?.topP == 0.95)
        #expect(entry.sampling?.topK == 20)
    }
}
