import Foundation
import CryptoKit
import SwiftUI

enum Pack: String, CaseIterable, Identifiable {
    case models, zhong, sense, hy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .models: return "Zipformer 14M + MarianMT INT8"
        case .zhong: return "Zipformer Multi-ZH INT8"
        case .sense: return "SenseVoice Small INT8"
        case .hy: return "Hy-MT3 1.8B Q4_K_M"
        }
    }
    var license: String {
        switch self {
        case .models: return "Zipformer & OPUS-MT · Apache 2.0 · R4kSo1997 ONNX"
        case .sense: return "FunASR Model 1.1"
        default: return "Apache 2.0"
        }
    }
    var folder: URL { modelRoot.appendingPathComponent(rawValue) }
    var files: [Artifact] {
        guard let text = try? String(contentsOf: resources.appendingPathComponent(rawValue+".tsv"), encoding: .utf8) else { return [] }
        let items = text.split(whereSeparator: \.isNewline).compactMap { Artifact(self, String($0)) }
        let count: [Pack: Int] = [.models: 7, .zhong: 5, .sense: 2, .hy: 1]
        return items.count == count[self] ? items : []
    }
    var size: Int64 { files.reduce(0) { $0 + $1.size } }
}

let resources = Bundle.main.bundleURL.appendingPathComponent("KinahData", isDirectory: true)
let modelRoot = URL.applicationSupportDirectory.appendingPathComponent("Models")

struct Artifact: Identifiable {
    let path, remote: URL
    let size: Int64
    let digest: String
    var id: String { path.path }
    var partial: URL { path.appendingPathExtension("part") }

    init?(_ pack: Pack, _ row: String) {
        let f = row.components(separatedBy: "\t")
        guard f.count == 4, let bytes = Int64(f[1]), bytes > 0, f[2].count == 64,
              let url = URL(string: f[3]), url.scheme == "https", url.host == "huggingface.co",
              url.lastPathComponent == f[0], ![".", ".."].contains(f[0]), !f[0].contains("/") else { return nil }
        path = pack.folder.appendingPathComponent(f[0])
        size = bytes
        digest = f[2]
        remote = url
    }
    func valid(_ url: URL) throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == Int(size) else { return false }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let bytes = try file.read(upToCount: 1024 * 1024), !bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data: bytes)
        }
        return hash.finalize().map { String(format:"%02x", $0) }.joined() == digest
    }
}

// Disk-backed Range downloads. Only a verified temporary file becomes a model.
private final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let file: Artifact
    private let progress: (Int64) -> Void
    private var sink: FileHandle?
    private var position: Int64 = 0
    private var error: Error?
    private var completion: CheckedContinuation<Void, Error>?
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var cancelled = false
    init(_ file: Artifact, progress: @escaping (Int64) -> Void) {
        self.file = file
        self.progress = progress
    }
    private func cancel() {
        lock.lock()
        cancelled = true
        task?.cancel()
        lock.unlock()
    }
    func run() async throws {
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                defer { lock.unlock() }
                if cancelled { cont.resume(throwing: CancellationError()); return }
                completion = cont
                let config = URLSessionConfiguration.ephemeral
                config.timeoutIntervalForRequest = 60
                config.timeoutIntervalForResource = 21600
                let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
                var request = URLRequest(url: file.remote)
                position = Int64((try? file.partial.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                if position >= file.size { position = 0 }
                if position > 0 { request.setValue("bytes=\(position)-", forHTTPHeaderField: "Range") }
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                task = session.dataTask(with: request)
                task?.resume()
            }
        }, onCancel: { self.cancel() })
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        do {
            guard let r = response as? HTTPURLResponse, r.url?.scheme == "https" else { throw URLError(.badServerResponse) }
            if r.statusCode == 200 { position = 0 }
            else if r.statusCode != 206 || r.value(forHTTPHeaderField:"Content-Range")?.hasPrefix("bytes \(position)-") != true {
                throw URLError(.badServerResponse)
            }
            if position == 0 { try Data().write(to: file.partial) }
            let stream = try FileHandle(forWritingTo: file.partial)
            try stream.seek(toOffset: UInt64(position))
            sink = stream
            completionHandler(.allow)
        } catch { self.error = error; completionHandler(.cancel) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            guard let sink, position + Int64(data.count) <= file.size else { throw URLError(.dataLengthExceedsMaximum) }
            try sink.write(contentsOf: data)
            let before = position
            position += Int64(data.count)
            if before / 524288 != position / 524288 || position == file.size { progress(position) }
        } catch { self.error = error; dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        do { try sink?.close() } catch { self.error = error }
        session.finishTasksAndInvalidate()
        if let issue = self.error ?? error { completion?.resume(throwing: issue) }
        else { completion?.resume() }
        completion = nil
    }
}

@MainActor
final class Models: ObservableObject {
    @Published private(set) var available = Set<Pack>()
    @Published private(set) var working: Pack?
    @Published private(set) var checking = true
    @Published var bytes: Int64 = 0
    @Published var error = ""
    private var operation: Task<Void, Never>?
    init() { verify() }
    func verify() {
        checking = true
        Task {
            available = await Task.detached(priority: .utility) {
                Set(Pack.allCases.filter { pack in
                    let files = pack.files
                    return !files.isEmpty && files.allSatisfy { (try? $0.valid($0.path)) == true }
                })
            }.value
            checking = false
        }
    }
    func pause() { operation?.cancel() }
    func install(_ pack: Pack) {
        guard !checking, working == nil else { return }
        working = pack
        error = ""
        bytes = 0
        operation = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            do {
                let fm = FileManager.default
                var dir = pack.folder
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                var attributes = URLResourceValues()
                attributes.isExcludedFromBackup = true
                try dir.setResourceValues(attributes)
                let files = pack.files
                guard !files.isEmpty else { throw URLError(.badURL) }
                var complete: Int64 = 0
                for file in files {
                    try Task.checkCancellation()
                    if try !file.valid(file.path) {
                        let previous = complete
                        if try !file.valid(file.partial) {
                            let stored = (try? file.partial.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
                            let needed = file.size - (Int64(stored) < file.size ? Int64(stored) : 0)
                            let space = try dir.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0
                            guard Int64(space) > needed + 64000000 else { throw CocoaError(.fileWriteOutOfSpace) }
                            try await Transfer(file) { n in
                                Task { @MainActor in if self.working == pack { self.bytes = previous + n } }
                            }.run()
                            guard try file.valid(file.partial) else {
                                try? fm.removeItem(at: file.partial)
                                throw CocoaError(.fileReadCorruptFile)
                            }
                        }
                        if fm.fileExists(atPath: file.path.path) { try fm.removeItem(at: file.path) }
                        try fm.moveItem(at: file.partial, to: file.path)
                    }
                    complete += file.size
                }
                await self.finished(pack, "")
            } catch {
                await self.finished(nil, Task.isCancelled ? "" : error.localizedDescription)
            }
        }
    }
    private func finished(_ pack: Pack?, _ message: String) {
        if let pack { available.insert(pack) }
        working = nil
        operation = nil
        error = message
    }
    func remove(_ pack: Pack) {
        guard working == nil, !checking else { return }
        do {
            if FileManager.default.fileExists(atPath: pack.folder.path) { try FileManager.default.removeItem(at: pack.folder) }
            available.remove(pack)
        } catch { self.error = error.localizedDescription }
    }
}
