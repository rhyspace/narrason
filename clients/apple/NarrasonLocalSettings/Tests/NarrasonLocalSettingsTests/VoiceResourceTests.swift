import Foundation
import Testing
@testable import NarrasonLocalSettings

@Test func voiceResourcesRoundTripAndRejectTraversal() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let resources = LocalVoiceResources(testRoot: root)
    let bytes = Data([1,2,3,4])
    let reference = try resources.put(bytes, under: "Avatars/reader/voices/sound/masters", extension: "wav")
    #expect(try resources.read(reference) == bytes)
    #expect(try resources.put(bytes, under: "Avatars/reader/voices/sound/masters", extension: "wav") == reference)
    #expect(throws: (any Error).self) { try resources.read("Avatars/../secret") }
    #expect(throws: (any Error).self) { try resources.put(bytes, under: "../../outside", extension: "wav") }
    try Data([9, 9]).write(to: root.appendingPathComponent(reference))
    #expect(throws: (any Error).self) { try resources.read(reference) }
}
