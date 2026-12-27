import Foundation

// Kept as a lightweight compatibility type for the original project template.
struct Item: Identifiable, Codable {
    let id: UUID
    var timestamp: Date

    init(id: UUID = UUID(), timestamp: Date = .now) {
        self.id = id
        self.timestamp = timestamp
    }
}
