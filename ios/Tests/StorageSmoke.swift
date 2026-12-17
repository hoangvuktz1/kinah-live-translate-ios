import Foundation

@main
struct StorageSmoke {
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        let storage = StorageCheck(directory: folder)
        let before = try await storage.previousCheck()
        precondition(before == nil)
        let first = try await storage.run()
        let reopened = StorageCheck(directory: folder)
        let saved = try await reopened.previousCheck()
        precondition(first == saved)

        let file = folder.appending(path: "installation-check.json")
        let utf8 = try String(contentsOf: file, encoding: .utf8)
        precondition(utf8.contains("Phiên dịch") && utf8.contains("即時翻譯"))
        try Data([0xFF]).write(to: file)
        do {
            _ = try await reopened.previousCheck()
            fatalError("Invalid JSON must not be accepted")
        } catch is DecodingError {}
        _ = try await reopened.run()
        print("Storage smoke passed: first launch, persistence, Unicode, corruption and retry")
    }
}
