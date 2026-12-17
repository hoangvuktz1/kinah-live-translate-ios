import Foundation

@main
struct JournalTest {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let lecture = Lecture(subject: "Kỹ thuật & AI <臺灣>")
        var row = Caption(id: 1, start: 16000, end: 48000, raw: "工业工程", chinese: "工業工程", pending: true)
        do {
            let db = try Journal(root: root, documents: root)
            try db.save(lecture)
            try db.save(lecture, row)
            try db.save(lecture, Caption(id: 0, start: 0, end: 14000, raw: "课程", chinese: "課程", vietnamese: "Khóa học"))
        }
        let db = try Journal(root: root, documents: root)
        let recovered = try db.export(lecture)
        precondition(recovered.notices.count == 1 && recovered.samples == 48000)
        let old = row
        row.stage = 3
        row.revision = 2
        row.vietnamese = "Kỹ thuật công nghiệp"
        row.pending = false
        try db.save(recovered, row)
        try db.save(recovered, old)
        let saved = try db.export(recovered)
        let rows = try db.lines(saved)
        precondition(rows.map(\.id) == [0,1] && rows.last == row && saved.file == recovered.file)
        let empty = Lecture(subject: "")
        do { _ = try db.export(empty); fatalError("Empty document") } catch StoreError.empty {}
        print(db.document(saved)!.path)
    }
}
