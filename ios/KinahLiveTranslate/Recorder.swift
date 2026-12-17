import AVFoundation
import SwiftUI
import UIKit

struct Book: Identifiable {
    let item: Lecture
    let url: URL?
    var id: String { item.id }
}

/// All SQLite calls for a session share this FIFO, including both exports.
/// At most 32 queued writes. Disk pressure propagates to the capture ring.
private final class Disk: @unchecked Sendable {
    private let queue = DispatchQueue(label:"kinah.journal",qos:.utility)
    private let capacity = DispatchSemaphore(value:32)
    private var db: Journal?
    private var outstanding = [String:Caption]()
    private var latest = [String:Lecture]()
    func submit(_ action: @escaping (Journal) throws -> Void, finished: (() -> Void)? = nil, fail: @escaping (Error) -> Void) {
        queue.async { [self] in
            defer { finished?() }
            do {
                if db == nil { db = try Journal(root:.applicationSupportDirectory, documents:.documentsDirectory) }
                if let db { try action(db) }
            } catch { fail(error) }
        }
    }

    func append(_ line: Caption, to lecture: Lecture, fail: @escaping (Error)->Void) {
        capacity.wait()
        submit({ [self] journal in
            let key = lecture.id + "/\(line.id)"
            do {
                try journal.save(lecture,line)
                outstanding.removeValue(forKey:key)
            } catch {
                outstanding[key] = line
                throw error
            }
        },finished:{ [capacity] in capacity.signal() },fail:fail)
    }

    func snapshot(_ item: Lecture, final: Bool, done: @escaping (Lecture,URL?)->Void,
                  fail: @escaping (Error)->Void) {
        submit({ [self] journal in
            for key in outstanding.keys.filter({ $0.hasPrefix(item.id+"/") }) {
                if let line = outstanding[key] { try journal.save(item,line) }
                outstanding.removeValue(forKey:key)
            }
            var current = latest[item.id] ?? item
            current.stopped = true
            try journal.save(current)
            current = try journal.export(current)
            if final { latest.removeValue(forKey:item.id) } else { latest[item.id] = current }
            done(current,journal.document(current))
        },fail:fail)
    }
}

@MainActor
final class Recorder: ObservableObject {
    enum State { case ready, loading, listening, draining, paused }
    @Published var state = State.ready
    @Published var rows = [Caption]()
    @Published var books = [Book]()
    @Published var samples: Int64 = 0
    @Published var peak: Float = 0
    @Published var depth = 0
    @Published var message = ""
    @Published var backend = ""
    @Published var saved: URL?
    @Published var current: Lecture?
    @Published var limited = false
    @Published var error = ""
    @Published var recordingRoute = ""
    private let disk = Disk()
    private var capture: Capture?
    private var pipeline: Pipeline?
    private var requested: RuntimeOptions?
    private var token = UUID()
    private var index = 0
    private var foreground = true
    private var memoryPressure = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var language = false

    init() { refresh() }
    var busy: Bool { state != .ready }
    private func tr(_ vi: String,_ zh: String) -> String { language ? zh : vi }

    func refresh() {
        disk.submit({ [weak self] db in
            let list = try db.list().map { Book(item:$0,url:db.document($0)) }
            DispatchQueue.main.async { self?.books = list }
        },fail:diskFailure)
    }

    private var diskFailure: (Error) -> Void {
        { [weak self] issue in
            DispatchQueue.main.async {
                guard let self else { return }
                self.error = self.tr("Không ghi được dữ liệu. Kiểm tra dung lượng và thử phục hồi bài giảng.", "無法儲存，請檢查儲存空間並嘗試復原。")
                if self.state == .listening { self.stop(pause:true,notice:self.error) }
            }
        }
    }

    func start(_ settings: RuntimeOptions, subject: String, traditional: Bool) {
        guard state == .ready || state == .paused, foreground else { return }
        let resuming = state == .paused
        if !resuming {
            language = traditional
            requested = settings
            saved = nil
            rows.removeAll()
            samples = 0
            index = 0
            current = nil
        }
        state = .loading
        message = ""
        error = ""
        memoryPressure = false
        token = UUID()
        let id = token
        let item = current ?? Lecture(subject:subject)
        let failure = diskFailure
        let writer = disk
        let config = requested ?? settings
        let startIndex = index
        let startSample = samples
        Task {
            do {
                guard await AVAudioApplication.requestRecordPermission() else {
                    error = tr("Cấp quyền micro trong Cài đặt của iPhone.", "請在 iPhone 設定允許使用麥克風。")
                    state = resuming ? .paused : .ready
                    return
                }
                guard foreground, UIApplication.shared.applicationState == .active else { throw Capture.Failure.input }
                let pipe = try await Task.detached(priority:.userInitiated) { [weak self] in
                    try Pipeline(config,start:startSample,index:startIndex,emit:{ line in
                        if line.stage > 0 { writer.append(line,to:item,fail:failure) }
                        DispatchQueue.main.async { self?.display(line,token:id) }
                    },problem:{ code in
                        DispatchQueue.main.async { self?.fault(id,code) }
                    },report:{ value in
                        DispatchQueue.main.async {
                            if self?.token == id { self?.backend = value }
                        }
                    })
                }.value
                guard foreground && token == id && UIApplication.shared.applicationState == .active else { throw Capture.Failure.input }
                var opening = item
                if !resuming { opening.began = Date() }
                let entry = opening
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void,Error>) in
                    writer.submit({ db in try db.save(entry); continuation.resume() },
                                  fail:{ continuation.resume(throwing:$0) })
                }
                current = entry
                guard foreground, UIApplication.shared.applicationState == .active else { throw Capture.Failure.input }
                let mic = Capture(feed:{ frame,n in pipe.accept(frame,count:n) },update:{ [weak self] meter in
                    DispatchQueue.main.async { self?.meter(meter,offset:startSample,token:id) }
                },problem:{ [weak self] code in
                    DispatchQueue.main.async { self?.fault(id,"PCM \(code)") }
                })
                pipeline = pipe
                updateLoad()
                try mic.start()
                capture = mic
                recordingRoute = AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName ?? "Micro"
                backend = pipe.profile.rawValue + " · MarianMT"
                state = .listening
            } catch {
                pipeline = nil
                capture = nil
                if !resuming, let failed = current {
                    writer.submit({ try $0.delete(failed) },fail:failure)
                    current = nil
                }
                self.error = tr("Không thể bắt đầu. Mở Kinah, kiểm tra micro, mô hình và bộ nhớ.", "無法開始，請檢查麥克風、模型與記憶體。") + " " + String(describing:error)
                state = resuming ? .paused : .ready
            }
        }
    }

    private func meter(_ meter: Meter, offset: Int64, token: UUID) {
        guard token == self.token, state == .listening else { return }
        samples = offset + meter.samples
        peak = meter.peak
        depth = meter.pendingMS
        updateLoad()
    }

    private func display(_ line: Caption, token: UUID) {
        guard token == self.token else { return }
        index = max(index,line.id+1)
        if let i = rows.lastIndex(where: { $0.id == line.id }) {
            let old = rows[i]
            if (line.revision,line.stage) < (old.revision,old.stage) { return }
            var value = line
            if line.stage == 0 && line.vietnamese.isEmpty && line.raw.hasPrefix(old.raw) {
                value.vietnamese = old.vietnamese
            }
            rows[i] = value
        } else if rows.last.map({ $0.id < line.id }) ?? true {
            rows.append(line)
            if rows.count > 250 { rows.removeFirst(30) }
        }
    }

    private func fault(_ id: UUID, _ code: String) {
        guard token == id else { return }
        stop(pause:true,notice:tr("Âm thanh bị gián đoạn hoặc xử lý quá tải. Có thể thiếu nội dung.", "音訊中斷或處理超載，可能遺失內容。")+" "+code)
    }

    func scene(_ active: Bool) {
        foreground = active
        updateLoad()
    }
    func pressure() {
        memoryPressure = true
        updateLoad()
    }
    private func updateLoad() {
        let process = ProcessInfo.processInfo
        let restricted = memoryPressure || depth >= 700 || process.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue || process.isLowPowerModeEnabled
        if limited != restricted { limited = restricted }
        pipeline?.setLoad(foreground:foreground,limited:restricted)
    }

    func interrupted(_ notification: Notification) {
        guard state == .listening else { return }
        if notification.name == AVAudioSession.interruptionNotification {
            guard let number = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  number == AVAudioSession.InterruptionType.began.rawValue else { return }
        } else if notification.name == AVAudioSession.routeChangeNotification {
            guard let code = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  [AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
                   AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue,
                   AVAudioSession.RouteChangeReason.noSuitableRouteForCategory.rawValue].contains(code) else { return }
        }
        stop(pause:true,notice:tr("Micro bị ngắt hoặc đổi thiết bị. Kiểm tra rồi bấm Tiếp tục.", "麥克風中斷或裝置已更換，請確認後繼續。"))
    }

    func stop(pause: Bool = false, notice: String = "") {
        guard state == .listening || (!pause && state == .paused), var item = current else { return }
        state = .draining
        message = notice
        if !notice.isEmpty { item.notices.append(notice) }
        let entry = item
        let writer = disk
        let failure = diskFailure
        let id = token
        let pipe = pipeline
        let completion: (Int64,Int32) -> Void = { [weak self] count, issue in
            var finished = entry
            finished.samples += count
            finished.stopped = !pause
            if issue != 0 && notice.isEmpty { finished.notices.append("PCM \(issue) · Gián đoạn âm thanh") }
            let result = finished
            let snapshot = {
                if !pause {
                    writer.snapshot(result,final:false,done:{ item,url in
                        DispatchQueue.main.async { self?.interim(item,url,token:id) }
                    },fail:{ _ in /* Final export retries from SQLite. */ })
                }
            }
            let complete = {
                if pause {
                    writer.submit({ db in try db.save(result) },fail:failure)
                    DispatchQueue.main.async { self?.paused(result,token:id) }
                } else {
                    writer.snapshot(result,final:true,done:{ item,url in
                        DispatchQueue.main.async { self?.ended(item,url,token:id,issue:nil) }
                    },fail:{ issue in
                        DispatchQueue.main.async { self?.ended(result,nil,token:id,issue:issue) }
                    })
                }
            }
            if let pipe { pipe.finish(snapshot:snapshot,complete:complete) }
            else { complete() }
        }
        if let capture { capture.stop(completion) } else { completion(0,0) }
        self.capture = nil
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName:"Kinah.save") { [weak self] in
            Task { @MainActor in self?.pipeline?.cancelAccuracy(); self?.endTask() }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in
            guard let self, self.token == id, self.state == .draining else { return }
            self.pipeline?.cancelAccuracy()
        }
    }

    private func endTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }
    private func interim(_ item: Lecture, _ url: URL?, token: UUID) {
        guard self.token == token, state == .draining else { return }
        samples = item.samples
        saved = url
        message = tr("Đã lưu bản Word đầu tiên. Đang chốt các đoạn còn chờ.", "已儲存初版 Word，正在完成剩餘段落。")
    }
    private func paused(_ item: Lecture, token: UUID) {
        guard self.token == token else { return }
        current = item
        samples = item.samples
        peak = 0
        pipeline = nil
        state = .paused
        endTask()
    }
    private func ended(_ item: Lecture,_ url: URL?,token: UUID,issue: Error?) {
        guard self.token == token else { return }
        current = nil
        samples = item.samples
        peak = 0
        pipeline = nil
        state = .ready
        saved = url ?? saved
        if let issue {
            if case StoreError.empty = issue {
                message = tr("Chưa có lời nói để lưu Word.", "沒有可儲存的語音內容。")
                disk.submit({ try $0.delete(item) },fail:diskFailure)
            } else { diskFailure(issue) }
        } else { message = tr("Đã lưu Word", "Word 已儲存") }
        refresh()
        endTask()
    }

    func recover(_ item: Lecture) {
        guard !busy else { return }
        disk.snapshot(item,final:true,done:{ [weak self] _,url in
            DispatchQueue.main.async { self?.saved = url; self?.refresh() }
        },fail:diskFailure)
    }
    func delete(_ item: Lecture) {
        guard !busy else { return }
        disk.submit({ try $0.delete(item) },fail:diskFailure)
        if item.file == saved?.lastPathComponent { saved = nil }
        refresh()
    }
}
