import Testing
@testable import AnyRouter

struct StoredJSONTests {
    @Test func aSecondReadOfTheSameMetadataDoesNotDecodeAgain() {
        let record = MessageRecord(role: .assistant, content: "hi")
        record.metadata = ResponseMetadata(provider: "On device", costUSD: 0)
        StoredJSON.decodes = 0
        let first = record.metadata
        let second = record.metadata
        #expect(first?.provider == "On device")
        #expect(second?.provider == "On device")
        #expect(StoredJSON.decodes == 1)
        record.metadata = ResponseMetadata(provider: "Changed", costUSD: 0)
        #expect(record.metadata?.provider == "Changed")
        #expect(StoredJSON.decodes == 2)
    }
}
