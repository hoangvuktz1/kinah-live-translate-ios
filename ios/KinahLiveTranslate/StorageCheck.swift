import Foundation

/// The file contains only a local timestamp and the two test labels.
actor StorageCheck {
    private let file: URL

    init(directory: URL = URL.applicationSupportDirectory) {
        file = directory.appending(path: "installation-check.json")
    }

    private struct Receipt: Codable, Equatable {
        let date: Date
        let vietnamese: String
        let traditional: String
    }

    func previousCheck() throws -> Date? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try read().date
    }

    func run() throws -> Date {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let value = Receipt(date: Date(), vietnamese: "Phiên dịch", traditional: "即時翻譯")
        let data = try JSONEncoder().encode(value)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        guard try read() == value else { throw CocoaError(.fileReadCorruptFile) }
        return value.date
    }

    private func read() throws -> Receipt {
        try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: file))
    }
}
