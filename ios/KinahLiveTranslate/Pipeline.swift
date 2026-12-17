import Foundation

enum Profile: String, CaseIterable {
    case eco = "Eco", fast = "Fast", sense = "SenseVoice", balanced = "Balanced", accuracy = "Accuracy"
    var second: Bool { self != .eco && self != .fast }
    var advanced: Bool { self == .accuracy || self == .balanced }
}

struct RuntimeOptions {
    let base: String
    let assets: String
    var profile: Profile
    let metal: Bool
    let glossary: Glossary
}

enum PipelineError: Error { case recognizer, translator }

/// A stream is fed serially from Capture. Fast translation and refinement have
/// separate bounded lanes. A final job owns a slot until its last revision.
final class Pipeline: @unchecked Sendable {
    private let options: RuntimeOptions
    var profile: Profile { options.profile }
    private let asr, mt: UnsafeMutableRawPointer
    private var sense: UnsafeMutableRawPointer?
    private var hy: UnsafeMutableRawPointer?
    private let fast = DispatchQueue(label: "kinah.marian", qos: .userInitiated)
    private let slow = DispatchQueue(label: "kinah.correction", qos: .utility)
    private let jobs = DispatchGroup()
    private let fastSlots = DispatchSemaphore(value: 8)
    private let slowSlots = DispatchSemaphore(value: 2)
    private let draftSlot = DispatchSemaphore(value: 1)
    private let gate = NSLock()
    private var active = true, stressed = false, retiring = false
    private var latest = (id: -1, revision: -1)
    private let emit: (Caption) -> Void
    private let problem: (String) -> Void
    private let report: (String) -> Void
    private var audio = [Float]()
    private var previous = ""
    private var requested = ""
    private var history = [String]()
    private var revision = 0
    private var position: Int64
    private var boundary: Int64
    private var firstVoice: Int64?
    private var lastRequest: Int64
    private var nextID: Int
    private var failed = false
    private var waiting = [Caption]()
    private var retryQueued = false

    init(_ config: RuntimeOptions, start: Int64 = 0, index: Int = 0,
         emit: @escaping (Caption) -> Void, problem: @escaping (String) -> Void,
         report: @escaping (String) -> Void) throws {
        var settings = config
        var stream = asr_open(config.base, config.assets, config.profile == .eco ? 0 : 1)
        if stream == nil && config.profile != .eco {
            stream = asr_open(config.base, config.assets, 0)
            settings.profile = .eco
            report("Eco · fallback")
        }
        guard let stream else { throw PipelineError.recognizer }
        guard let translator = mt_open(config.base, config.assets) else {
            asr_close(stream)
            throw PipelineError.translator
        }
        asr = stream
        mt = translator
        options = settings
        self.emit = emit
        self.problem = problem
        self.report = report
        nextID = index
        position = start
        boundary = start
        lastRequest = start - 5760
        audio.reserveCapacity(198000)
        _ = mt_translate(mt,"你好")
    }
    deinit {
        asr_close(asr)
        mt_close(mt)
        sense_close(sense)
        hy_close(hy)
    }

    func setLoad(foreground: Bool, limited: Bool) {
        gate.lock()
        let resume = (!active || stressed) && foreground && !limited
        active = foreground
        stressed = limited
        if !active || stressed { hy_cancel(hy) }
        let shouldQueue = resume && !retryQueued && !retiring
        if shouldQueue { retryQueued = true; jobs.enter() }
        gate.unlock()
        if shouldQueue {
            slow.async { [self] in
                let queued = waiting
                waiting.removeAll()
                for item in queued { improveTranslation(item, context: []) }
                gate.lock()
                retryQueued = false
                gate.unlock()
                jobs.leave()
            }
        }
    }

    func cancelAccuracy() {
        gate.lock()
        retiring = true
        hy_cancel(hy)
        gate.unlock()
    }

    private func allowed(_ high: Bool) -> Bool {
        gate.lock()
        defer { gate.unlock() }
        return !retiring && !stressed && (!high || active)
    }

    private func tw(_ source: String) -> String {
        // Preserve explicit names and course titles verbatim through OpenCC.
        var parts = [(source,false)]
        for word in options.glossary.protected {
            parts = parts.flatMap { pair -> [(String,Bool)] in
                if pair.1 { return [pair] }
                var result = [(String,Bool)]()
                for (index,part) in pair.0.components(separatedBy: word).enumerated() {
                    if index > 0 { result.append((word,true)) }
                    result.append((part,false))
                }
                return result
            }
        }
        return parts.map { part,keep in
            keep ? part : tw_text(mt,part).map { String(cString:$0) } ?? part
        }.joined()
    }

    private func translated(_ source: Caption) -> Caption {
        var row = source
        let text = source.corrected.precomposedStringWithCompatibilityMapping
        row.fast = mt_translate(mt,text).map { String(cString: $0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        row.vietnamese = row.fast
        row.review = source.review || Review.suspect(row.chinese,row.fast,options.glossary)
        return row
    }

    func accept(_ samples: [Float], count: Int) {
        if !failed { process(samples,count,false) }
    }

    /// Must be called once after the producer has stopped. The snapshot callback
    /// runs after the last raw segment, without waiting for any language model.
    func finish(snapshot: () -> Void, complete: @escaping () -> Void) {
        if !failed { process([],0,true) }
        gate.lock()
        retryQueued = true
        gate.unlock()
        snapshot()
        jobs.notify(queue: .global(qos: .utility), execute: complete)
    }

    private func process(_ frame: [Float], _ n: Int, _ finish: Bool) {
        var end: Int32 = 0, speech: Int32 = 0
        guard let value = asr_step(asr,frame,Int32(n),finish ? 1 : 0,&end,&speech) else {
            failed = true
            problem("ASR")
            return
        }
        if speech != 0 && firstVoice == nil { firstVoice = position }
        if options.profile.second && n > 0 { audio.append(contentsOf: frame.prefix(n)) }
        position += Int64(n)
        let source = Review.spoken(String(cString: value))
        let last = previous
        if source != previous || end != 0 {
            let raw = end != 0 && source.isEmpty ? last : source
            previous = source
            revision += 1
            gate.lock()
            latest = (nextID,revision)
            gate.unlock()
            if !raw.isEmpty || end == 2 {
                var row = Caption(id:nextID,start:max(boundary,(firstVoice ?? boundary)-5120),
                                  end:position,revision:revision,partial:last,raw:raw,corrected:raw,chinese:tw(raw))
                if end == 0 {
                    emit(row)
                    let stable = last.commonPrefix(with: raw)
                    if stable.count >= 3 && position-lastRequest >= 5760 &&
                        (!stable.hasPrefix(requested) || stable.count-requested.count >= 4) &&
                        draftSlot.wait(timeout:.now()) == .success {
                        requested = stable
                        lastRequest = position
                        row.corrected = stable
                        submitDraft(row)
                    }
                } else {
                    row.stage = 1
                    row.pending = !raw.isEmpty || options.profile.second
                    if source.isEmpty { row.review = true }
                    submit(row)
                    nextID += 1
                }
            }
        }
        if end != 0 {
            previous = ""
            requested = ""
            revision = 0
            firstVoice = nil
            boundary = position
            if options.profile.second { audio = Array(audio.suffix(5120)) }
        }
    }

    private func submitDraft(_ row: Caption) {
        jobs.enter()
        fast.async { [self] in
            defer { draftSlot.signal(); jobs.leave() }
            let result = translated(row)
            gate.lock()
            let current = latest.id == row.id && latest.revision == row.revision
            gate.unlock()
            if current { emit(result) }
        }
    }

    private func submit(_ source: Caption) {
        var row = source
        let selective = options.profile == .balanced && row.chinese.count < 6 &&
            options.glossary.hits(row.chinese).isEmpty && !row.chinese.contains(where: \.isNumber)
        let refine = options.profile.second && !selective && allowed(false) && slowSlots.wait(timeout:.now()) == .success
        let clip = refine ? audio : []
        if options.profile.second && !refine { row.reason = selective ? "selective" : "limited" }
        emit(row)
        if fastSlots.wait(timeout: .now()) != .success {
            if refine { slowSlots.signal() }
            row.reason = "overload"
            row.review = true
            row.stage = 2
            emit(row)
            problem("queue")
            return
        }
        let context = history
        if !row.chinese.isEmpty { history = [row.chinese] }
        jobs.enter()
        fast.async { [self, row] in
            defer { fastSlots.signal() }
            var result = row.raw.isEmpty ? row : translated(row)
            result.stage = 2
            result.pending = options.profile.second || result.vietnamese.isEmpty
            emit(result)
            if !refine { jobs.leave(); return }
            slow.async { [self, result] in
                defer { slowSlots.signal(); jobs.leave() }
                refineASR(result, clip: clip, context: context)
            }
        }
    }

    private func refineASR(_ input: Caption, clip: [Float], context: [String]) {
        guard allowed(false) else { return }
        report("SenseVoice")
        if sense == nil { sense = sense_open(options.base) }
        var row = input
        guard let sense, let value = sense_run(sense,clip,Int32(clip.count)) else {
            row.reason = "sense/error"
            row.stage = 3
            row.review = true
            emit(row)
            return
        }
        row.sense = Review.spoken(String(cString: value))
        let normalized = tw(row.sense)
        let (replace,reason) = Review.decide(row.chinese,normalized,options.glossary)
        row.reason = reason
        if replace {
            row.revision += 1
            row.chinese = normalized
            row.corrected = row.sense
            row.review = false
            row.vietnamese = ""
            row.fast = ""
            row.stage = 1
            emit(row)
            row = fast.sync { translated(row) }
        } else if reason != "agree" { row.review = true }
        row.stage = 3
        row.pending = options.profile.advanced
        emit(row)
        if options.profile.advanced { improveTranslation(row,context:context) }
        else { report("MarianMT") }
    }

    private func improveTranslation(_ input: Caption, context: [String]) {
        var row = input
        guard !row.chinese.isEmpty, !Review.blocked(row.chinese) else { return }
        guard allowed(true) else {
            if waiting.count < 2 { waiting.append(row) }
            return
        }
        if hy == nil {
            report("Hy-MT3 …")
            let path = options.base + "/hy/Hy-MT3-1.8B-Q4_K_M.gguf"
            let opened = hy_open(path,options.metal ? 1 : 0)
            gate.lock()
            hy = opened
            gate.unlock()
        }
        let prompt = promptFor(row.chinese,context)
        gate.lock()
        guard active, !retiring, !stressed, let handle = hy else {
            gate.unlock()
            report("MarianMT · fallback")
            return
        }
        hy_ready(handle)
        gate.unlock()
        report(hy_gpu(handle) != 0 ? "Hy-MT3 · Metal" : "Hy-MT3 · CPU")
        let limit = Int32(min(384,max(36,row.chinese.count*4+24)))
        row.hy = hy_run(handle,prompt,limit).flatMap { String(validatingUTF8:$0) }?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        if row.hy.isEmpty && !allowed(true) {
            if waiting.count < 2 { waiting.append(row) }
            return
        }
        row.stage = 4
        if !Review.suspect(row.chinese,row.hy,options.glossary) {
            row.vietnamese = row.hy
            row.pending = false
            row.review = !["agree","substitution"].contains(row.reason)
        } else {
            row.reason += "/hy/fallback"
            row.review = true
        }
        emit(row)
        report("MarianMT")
    }

    private func promptFor(_ source: String, _ context: [String]) -> String {
        func clean(_ s: String) -> String {
            s.replacingOccurrences(of: #"[\p{Cc}]+"#,with:" ",options:.regularExpression)
             .replacingOccurrences(of:"<｜",with:"＜｜").replacingOccurrences(of:"【",with:"[").replacingOccurrences(of:"】",with:"]")
        }
        let text = clean(source)
        let standard = "将以下文本翻译为 越南语，注意**只需要输出翻译后的结果，不要额外解释**：\n\n" + text
        let terms = options.glossary.hits(source).prefix(8).map { clean($0.0)+" 翻译成 "+clean($0.1) }
        if !terms.isEmpty { return "参考下面的翻译：\n"+terms.joined(separator:"\n")+"\n"+standard }
        if let prior = context.last, !Review.blocked(prior) {
            return "【背景信息】\n"+clean(String(prior.prefix(160)))+"\n\n请结合背景信息将以下文本翻译为 越南语。\n\n【待翻译文本】\n"+text
        }
        return standard
    }
}
