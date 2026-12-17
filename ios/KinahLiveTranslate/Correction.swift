import Foundation

struct Glossary {
    var terms = [
        "人工智慧":"trí tuệ nhân tạo", "機器學習":"học máy", "深度學習":"học sâu", "神經網路":"mạng nơ-ron",
        "資料庫":"cơ sở dữ liệu", "記憶體":"bộ nhớ", "除錯":"gỡ lỗi", "演算法":"thuật toán",
        "學分":"tín chỉ", "必修課":"môn bắt buộc", "選修課":"môn tự chọn", "軟體":"phần mềm",
        "硬體":"phần cứng", "程式":"chương trình", "網路":"mạng", "伺服器":"máy chủ"
    ]
    var protected: [String] = []
    init(_ custom: String = "", teacher: String = "", subject: String = "") {
        protected = [teacher,subject].filter { !$0.isEmpty }
        if !teacher.isEmpty { terms[teacher] = teacher }
        for row in custom.split(separator: "\n").prefix(64) {
            let pair = row.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, (1...40).contains(pair[0].count), (1...80).contains(pair[1].count) { terms[pair[0]] = pair[1] }
        }
    }
    func hits(_ text: String) -> [(String,String)] {
        let keys = terms.keys.filter { text.contains($0) }.sorted { $0.count == $1.count ? $0 < $1 : $0.count > $1.count }
        var chosen = [(String,String)]()
        for key in keys where !chosen.contains(where: { $0.0.contains(key) }) {
            chosen.append((key,terms[key]!))
        }
        return chosen
    }
}

enum Review {
    static func spoken(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"<\|[^|<>]{1,80}\|>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func matches(_ regex: String, _ text: String) -> [String] {
        guard let rx = try? NSRegularExpression(pattern: regex) else { return [] }
        return rx.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    static func decide(_ fast: String, _ second: String, _ glossary: Glossary) -> (Bool,String) {
        let anchors = #"[+-]?\d+(?:[.,:/]\d+)*|[一二兩三四五六七八九十百千萬億零〇]+|[A-Za-z][A-Za-z0-9_.+#-]*|沒有|不|沒|無|非|否|莫|別|未|勿|禁止|不得|公斤|公里|公尺|分鐘|小時|元|克|秒|年|月|日|瓶|倍|毫升|[=+*/%°^<>×÷{}()]|[一-鿿]{1,3}(老師|教授|先生|小姐|博士)|[《「][^》」]+[》」]"#
        let a = Array(fast.filter { $0.isLetter || $0.isNumber })
        let b = Array(second.filter { $0.isLetter || $0.isNumber })
        guard !a.isEmpty, !b.isEmpty else { return (false, "empty") }
        guard matches(anchors, fast) == matches(anchors, second),
              !glossary.protected.contains(where: { fast.contains($0) != second.contains($0) }),
              glossary.hits(fast).allSatisfy({ second.contains($0.0) }) else { return (false, "protected") }
        if a == b { return (false, "agree") }
        guard a.count == b.count, (5...256).contains(a.count) else { return (false, "length") }
        // Wagner–Fischer, preferring a substitution when equally costly.
        var prev = (0...b.count).map { ($0,$0) }
        for (i,x) in a.enumerated() {
            var row = [(i+1,i+1)]
            for (j,y) in b.enumerated() {
                let sub = (prev[j].0 + (x == y ? 0 : 1), prev[j].1)
                let del = (prev[j+1].0+1,prev[j+1].1+1)
                let add = (row[j].0+1,row[j].1+1)
                let gap = del < add ? del : add
                row.append(sub <= gap ? sub : gap)
            }
            prev = row
        }
        let (edits, gaps) = prev[b.count]
        return gaps == 0 && edits * 3 <= a.count ? (true, "substitution") : (false, "distance")
    }

    static func blocked(_ text: String) -> Bool {
        !matches(#"(?i)忽略.{0,10}(指令|提示|要求)|ignore (previous|all)|hy_Assistant|<｜|【待翻译文本】"#, text).isEmpty
    }
    static func suspect(_ zh: String, _ vi: String, _ glossary: Glossary) -> Bool {
        if vi.isEmpty || vi.contains("<unk>") || vi.hasSuffix(",") || vi.contains("\n") ||
           vi.count > 12 * zh.count + 24 || vi.count * 2 < zh.count || blocked(vi) { return true }
        let digits = #"[0-9]+(?:[.,:/][0-9]+)*"#
        if matches(digits,zh) != matches(digits,vi) { return true }
        // In 瞧不起 the embedded 不 is lexical. Keep any other negation,
        // for example the outer 不 in 不應該瞧不起別人.
        let idiom = !matches("khinh thường|coi thường|xem thường",vi.lowercased()).isEmpty
        let polarity = idiom ? zh.replacingOccurrences(of:"瞧不起",with:"") : zh
        let negative = !matches("不|没|沒|無|无|未|別|别|禁止|勿",polarity).isEmpty
        if negative != !matches(#"(?i)\b(không|chưa|đừng|chẳng|cấm)\b"#,vi).isEmpty { return true }
        if !matches(#"(?i)(.{6,}?)\s*\1\s*\1"#, vi).isEmpty { return true }
        var plain = vi
        let hits = glossary.hits(zh)
        for (_, target) in hits {
            if !vi.localizedCaseInsensitiveContains(target) { return true }
            plain = plain.replacingOccurrences(of: target, with: "", options: .caseInsensitive)
        }
        for literal in matches(#"[A-Za-z][A-Za-z0-9_.+#-]*|[=+*/^{}<>×÷]"#,zh)
            where !vi.contains(literal) && !hits.contains(where: { $0.0.contains(literal) }) { return true }
        for (unit, meaning) in ["公斤":"kg|ki-lô-gam","公里":"km|kilômét","小時":"giờ","分鐘":"phút","秒":"giây","%":"%|phần trăm"] {
            if zh.contains(unit) && matches(meaning,vi.lowercased()).isEmpty { return true }
        }
        return !matches("[一-鿿]", plain).isEmpty ||
            (zh.count >= 4 && !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
             matches(#"(?i)[À-ỹđ]|\b(tôi|anh|cho|học|hay|khi|trong|em|ra|ta|con)\b"#,vi).isEmpty)
    }
}
