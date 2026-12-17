import AVFoundation
import Foundation

struct Meter {
    let samples: Int64
    let peak: Float
    let pendingMS: Int
}

private final class RingHandle: @unchecked Sendable {
    let ptr: UnsafeMutableRawPointer
    init(_ rate: Double) throws {
        guard let p = pcm_open(Int32(rate.rounded())) else { throw Capture.Failure.input }
        ptr = p
    }
    deinit { pcm_close(ptr) }
}

/// One instance per uninterrupted stretch. Stop removes the tap immediately,
/// then drains the ring on its own queue before finishing recognition.
final class Capture {
    enum Failure: Error { case input }
    private let engine = AVAudioEngine()
    private let work = DispatchQueue(label: "kinah.input", qos: .userInitiated)
    private var pump: DispatchSourceTimer?
    private var ring: RingHandle?
    private var total: Int64 = 0
    private var peak: Float = 0
    private var nextReport: Int64 = 0
    private var scratch = [Float](repeating: 0, count: 320)
    private var notified = false
    private var tapped = false
    private let feed: ([Float], Int) -> Void
    private let update: (Meter) -> Void
    private let problem: (Int32) -> Void

    init(feed: @escaping ([Float], Int) -> Void, update: @escaping (Meter) -> Void,
         problem: @escaping (Int32) -> Void) {
        self.feed = feed
        self.update = update
        self.problem = problem
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement)
            try? session.setPreferredIOBufferDuration(0.02)
            try session.setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.commonFormat == .pcmFormatFloat32,
                  !format.isInterleaved else { throw Failure.input }
            let handle = try RingHandle(format.sampleRate)
            ring = handle
            input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate * 0.02),
                             format: format) { buffer, time in
                if buffer.frameLength > 0 {
                    pcm_write(handle.ptr, buffer.floatChannelData?[0], Int32(buffer.frameLength),
                              time.isSampleTimeValid ? time.sampleTime : -1)
                }
            }
            tapped = true
            engine.prepare()
            try engine.start()
            let timer = DispatchSource.makeTimerSource(queue: work)
            timer.schedule(deadline: .now(), repeating: .milliseconds(20))
            timer.setEventHandler { [weak self] in self?.drain(false) }
            pump = timer
            timer.resume()
        } catch {
            deactivate()
            throw error
        }
    }

    private func deactivate() {
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func stop(_ done: @escaping (Int64, Int32) -> Void) {
        deactivate()
        pump?.cancel()
        work.async { [self] in
            drain(true)
            let error = ring.map { pcm_problem($0.ptr) } ?? 0
            done(total, error)
        }
    }

    private func drain(_ final: Bool) {
        guard let ring else { return }
        var count = 0
        repeat {
            let n = Int(pcm_read(ring.ptr, &scratch, 320, final ? 1 : 0))
            if n == 0 { break }
            for i in 0..<n { peak = max(peak, abs(scratch[i])) }
            total += Int64(n)
            feed(scratch, n)
            count += 1
        } while final || count < 12
        if total >= nextReport || final {
            update(Meter(samples: total, peak: peak, pendingMS: Int(pcm_pending(ring.ptr))))
            peak = 0
            nextReport = total + 4000
        }
        let code = pcm_problem(ring.ptr)
        if code != 0 && !notified {
            notified = true
            problem(code)
        }
    }
}
