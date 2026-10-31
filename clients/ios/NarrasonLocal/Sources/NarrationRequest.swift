import Foundation

struct NarrationRequest: Identifiable, Sendable {
    let id: UUID
    let text: String

    init(text: String) {
        id = UUID()
        self.text = text
    }
}
