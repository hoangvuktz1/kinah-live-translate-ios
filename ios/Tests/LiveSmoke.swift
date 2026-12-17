import Foundation

// Linux host test of production Swift + C++ with genuine 16 kHz mono raw PCM.
// Arguments are model root, resources, PCM file, profile and output directory.
@main
struct LiveSmoke {
    static func main() throws {
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath:args[5])
        let db = try Journal(root:root,documents:root)
        let data = try Data(contentsOf:URL(fileURLWithPath:args[3]))
        let samples = data.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        var lecture = Lecture(subject:"語言")
        lecture.samples = Int64(samples.count)
        lecture.stopped = true
        try db.save(lecture)
        let io = DispatchQueue(label:"test.journal")
        let finished = DispatchSemaphore(value:0)
        var partial = 0, firstFinal = 0
        let options = RuntimeOptions(base:args[1], assets:args[2], profile:Profile(rawValue:args[4])!, metal:false, glossary:Glossary())
        let pipeline = try Pipeline(options,emit:{ row in
            io.sync {
                if row.stage == 0 { partial += 1 }
                else { if firstFinal == 0 { firstFinal = row.revision }; try! db.save(lecture,row) }
            }
        }, problem: { fatalError($0) }, report: { print($0) })
        for offset in stride(from:0,to:samples.count,by:320) {
            let frame = Array(samples[offset..<min(samples.count,offset+320)])
            pipeline.accept(frame,count:frame.count)
        }
        var first = lecture
        pipeline.finish(snapshot: { io.sync { first = try! db.export(lecture) } },
                        complete: { finished.signal() })
        precondition(finished.wait(timeout:.now()+100) == .success)
        let result = try db.export(first)
        let rows = try db.lines(result)
        precondition(partial>0 && rows.count==1 && result.file==first.file)
        let line = rows[0]
        print("Stages",partial,line.stage,line.revision,line.raw,line.sense,line.reason,line.chinese,line.fast,line.hy,line.vietnamese)
        precondition(!line.vietnamese.isEmpty)
        if options.profile == .accuracy {
            precondition(line.stage==4 && !line.hy.isEmpty && line.revision==firstFinal+1 && line.chinese.contains("極度") && line.vietnamese==line.hy && !line.pending)
        }
        print(db.document(result)!.path)
    }
}
