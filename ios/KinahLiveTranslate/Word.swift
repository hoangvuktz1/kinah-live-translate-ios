import Foundation

/// Small ZIP32 writer for the fixed set of OOXML parts. Store without compression.
/// UTF-8 filenames, CRC32 and central directory, no ZIP64 or arbitrary input paths.
private struct WordArchive {
    private static let table: [UInt32] = (0..<256).map { i in
        var v = UInt32(i)
        for _ in 0..<8 { v = (v >> 1) ^ (v & 1 == 1 ? 0xedb88320 : 0) }
        return v
    }
    private var data = Data(), directory = Data()
    private var count = 0
    mutating func add(_ name: String, _ xml: String) throws {
        let file = Data(name.utf8)
        let content = Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" + xml).utf8)
        guard data.count + content.count < Int(UInt32.max) - 65536 else { throw StoreError.database }
        let crc = ~content.reduce(UInt32.max) { ($0 >> 8) ^ Self.table[Int(($0 ^ UInt32($1)) & 255)] }
        var fields = Data()
        fields.short(20, 2048, 0, 0, 33)
        fields.long(crc, UInt32(content.count), UInt32(content.count))
        fields.short(UInt16(file.count), 0)
        directory.long(0x02014b50)
        directory.short(20)
        directory.append(fields)
        directory.short(0, 0, 0)
        directory.long(0, UInt32(data.count))
        directory.append(file)
        data.long(0x04034b50)
        data.append(fields)
        data.append(file)
        data.append(content)
        count += 1
    }
    mutating func finish() -> Data {
        let offset = UInt32(data.count)
        data.append(directory)
        data.long(0x06054b50)
        data.short(0, 0, UInt16(count), UInt16(count))
        data.long(UInt32(directory.count), offset)
        data.short(0)
        return data
    }
}
private extension Data {
    mutating func short(_ values: UInt16...) {
        for n in values { append(UInt8(truncatingIfNeeded: n)); append(UInt8(n >> 8)) }
    }
    mutating func long(_ values: UInt32...) {
        for n in values { short(UInt16(truncatingIfNeeded: n), UInt16(n >> 16)) }
    }
}

enum Word {
    static func make(_ lecture: Lecture, _ rows: [Caption]) throws -> Data {
        guard !rows.isEmpty else { throw StoreError.empty }
        guard Set(rows.map(\.id)).count == rows.count else { throw StoreError.duplicate }
        func escape(_ str: String) -> String {
            String(str.unicodeScalars.filter { $0.value >= 32 && $0.value != 0xfffe && $0.value != 0xffff })
                .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        let r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let rel = "http://schemas.openxmlformats.org/package/2006/relationships"
        let type = "application/vnd.openxmlformats-officedocument.wordprocessingml."
        var zip = WordArchive()
        try zip.add("[Content_Types].xml", """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/word/document.xml" ContentType="\(type)document.main+xml"/>
        <Override PartName="/word/styles.xml" ContentType="\(type)styles+xml"/>
        <Override PartName="/word/footer1.xml" ContentType="\(type)footer+xml"/>
        <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>
        """)
        try zip.add("_rels/.rels", """
        <Relationships xmlns="\(rel)"><Relationship Id="rId1" Type="\(r)/officeDocument" Target="word/document.xml"/>
        <Relationship Id="rId2" Type="\(rel)/metadata/core-properties" Target="docProps/core.xml"/></Relationships>
        """)
        try zip.add("docProps/core.xml", """
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Bản phiên dịch bài giảng \(escape(lecture.subject))</dc:title><dc:creator>Kinah Live Translate</dc:creator></cp:coreProperties>
        """)
        try zip.add("word/_rels/document.xml.rels", """
        <Relationships xmlns="\(rel)"><Relationship Id="rId1" Type="\(r)/styles" Target="styles.xml"/>
        <Relationship Id="rId2" Type="\(r)/footer" Target="footer1.xml"/></Relationships>
        """)
        try zip.add("word/styles.xml", """
        <w:styles xmlns:w="\(w)"><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:pPr><w:spacing w:after="90"/></w:pPr><w:rPr><w:rFonts w:ascii="Calibri" w:eastAsia="Microsoft JhengHei" w:hAnsi="Calibri"/><w:sz w:val="24"/></w:rPr></w:style></w:styles>
        """)
        try zip.add("word/footer1.xml", """
        <w:ftr xmlns:w="\(w)"><w:p><w:pPr><w:jc w:val="right"/></w:pPr><w:r><w:t>Kinah  ·  </w:t></w:r><w:fldSimple w:instr="PAGE"/></w:p></w:ftr>
        """)
        var body = ""
        func line(_ text: String, _ size: Int, _ color: String) {
            body += """
            <w:p><w:r><w:rPr><w:color w:val="\(color)"/><w:sz w:val="\(size)"/></w:rPr><w:t xml:space="preserve">\(escape(text))</w:t></w:r></w:p>
            """
        }
        line("KINAH LIVE TRANSLATE", 22, "2563EB")
        line("BẢN PHIÊN DỊCH BÀI GIẢNG", 36, "0F172A")
        if !lecture.subject.isEmpty { line(lecture.subject, 26, "334155") }
        line(lecture.began.formatted(date: .numeric, time: .standard) + "  ·  " + lecture.duration, 21, "475569")
        for warning in lecture.notices { line(warning, 20, "92400E") }
        for row in rows {
            line(clockText(row.start) + "  " + row.status, 19, "64748B")
            if !row.chinese.isEmpty { line(row.chinese, 25, "1D4ED8") }
            if !row.vietnamese.isEmpty { line(row.vietnamese, 26, "0F172A") }
            else if !row.raw.isEmpty { line("[Chưa có bản dịch]", 22, "92400E") }
        }
        try zip.add("word/document.xml", """
        <w:document xmlns:w="\(w)" xmlns:r="\(r)"><w:body>\(body)<w:sectPr><w:footerReference w:type="default" r:id="rId2"/><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1080" w:right="1080" w:bottom="1080" w:left="1080" w:header="500" w:footer="500" w:gutter="0"/></w:sectPr></w:body></w:document>
        """)
        return zip.finish()
    }
}
