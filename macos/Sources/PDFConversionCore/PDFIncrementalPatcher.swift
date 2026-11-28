import Foundation

struct PDFOutlineTarget {
    let title: String
    let pageIndex: Int
    let pageHeightPt: Double
}

/// Appends `/Info` (`/Producer`, metadata) and `/Outlines` (bookmarks) as a standard
/// PDF incremental update so `CGContext`-written PDFs never need a second full-file
/// `PDFDocument.write` pass that decompresses and recompresses image streams.
enum PDFIncrementalPatcher {
    static func patch(
        pdfURL: URL,
        metadata: PDFMetadataOptions,
        outlines: [PDFOutlineTarget]
    ) throws {
        let fileData = try Data(contentsOf: pdfURL, options: .mappedIfSafe)
        let originalSize = fileData.count
        guard originalSize > 32 else { return }

        let oldStartXref = try findStartXref(in: fileData)
        let (xrefOffsets, trailerDict) = try parseXrefAndTrailer(in: fileData, startXref: oldStartXref)

        guard let rootRef = parseObjectRef(in: trailerDict, key: "/Root"),
              let oldSize = parseInt(in: trailerDict, key: "/Size") else {
            return
        }
        let infoRef = parseObjectRef(in: trailerDict, key: "/Info")

        guard let rootBody = readObjectDictionary(in: fileData, objNum: rootRef, xref: xrefOffsets),
              let pagesRef = parseObjectRef(in: rootBody, key: "/Pages") else {
            return
        }

        let pageObjRefs = collectLeafPageRefs(in: fileData, pagesObjNum: pagesRef, xref: xrefOffsets)
        if outlines.contains(where: { $0.pageIndex < 0 || $0.pageIndex >= pageObjRefs.count }) {
            return
        }

        var nextObj = oldSize
        var newObjects: [(objNum: Int, body: String)] = []

        // 1. Updated /Info object (preserving CreationDate/ModDate when present, always setting Producer & user metadata)
        let newInfoObjNum = infoRef ?? nextObj
        if infoRef == nil { nextObj += 1 }
        let existingInfoBody = infoRef.flatMap { readObjectDictionary(in: fileData, objNum: $0, xref: xrefOffsets) }
        newObjects.append((newInfoObjNum, buildInfoDictionary(metadata: metadata, existingInfo: existingInfoBody)))

        // 2. Outlines (if requested)
        var newOutlinesObjNum: Int?
        if !outlines.isEmpty {
            let rootOutlinesObj = nextObj
            nextObj += 1
            let itemObjNums = (0..<outlines.count).map { _ -> Int in
                defer { nextObj += 1 }
                return nextObj
            }

            let firstObj = itemObjNums.first!
            let lastObj = itemObjNums.last!
            newObjects.append((
                rootOutlinesObj,
                "<< /Type /Outlines /First \(firstObj) 0 R /Last \(lastObj) 0 R /Count \(outlines.count) >>"
            ))

            for (idx, entry) in outlines.enumerated() {
                let objNum = itemObjNums[idx]
                let pageObj = pageObjRefs[entry.pageIndex]
                var parts: [String] = [
                    "/Title \(encodePDFString(entry.title))",
                    "/Parent \(rootOutlinesObj) 0 R",
                ]
                if idx > 0 {
                    parts.append("/Prev \(itemObjNums[idx - 1]) 0 R")
                }
                if idx + 1 < itemObjNums.count {
                    parts.append("/Next \(itemObjNums[idx + 1]) 0 R")
                }
                let topY = String(format: "%.2f", entry.pageHeightPt)
                parts.append("/Dest [ \(pageObj) 0 R /XYZ 0 \(topY) null ]")
                newObjects.append((objNum, "<< \(parts.joined(separator: " ")) >>"))
            }
            newOutlinesObjNum = rootOutlinesObj
        }

        // 3. Updated /Catalog (reuse existing rootRef number if outlines added)
        if let outlinesObj = newOutlinesObjNum {
            let catalogBody = "<< /Type /Catalog /Pages \(pagesRef) 0 R /Outlines \(outlinesObj) 0 R >>"
            newObjects.append((rootRef, catalogBody))
        }

        // Build incremental update bytes
        var appendStr = "\n"
        var writtenOffsets: [(objNum: Int, offset: Int)] = []
        for item in newObjects {
            let offset = originalSize + appendStr.utf8.count
            writtenOffsets.append((item.objNum, offset))
            appendStr += "\(item.objNum) 0 obj\n\(item.body)\nendobj\n"
        }

        let newXrefOffset = originalSize + appendStr.utf8.count
        appendStr += "xref\n"
        // Write individual 1-entry subsections sorted by object number (valid per PDF 1.4+ spec)
        for entry in writtenOffsets.sorted(by: { $0.objNum < $1.objNum }) {
            appendStr += "\(entry.objNum) 1\n"
            appendStr += String(format: "%010d 00000 n \n", entry.offset)
        }

        var trailerEntries = [
            "/Size \(nextObj)",
            "/Prev \(oldStartXref)",
            "/Root \(rootRef) 0 R",
            "/Info \(newInfoObjNum) 0 R",
        ]
        if let idPart = extractIDArray(from: trailerDict) {
            trailerEntries.append("/ID \(idPart)")
        }
        appendStr += "trailer\n<< \(trailerEntries.joined(separator: " ")) >>\n"
        appendStr += "startxref\n\(newXrefOffset)\n%%EOF\n"

        guard let appendData = appendStr.data(using: .utf8) else { return }
        let handle = try FileHandle(forWritingTo: pdfURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: appendData)
        try handle.synchronize()
        _ = fileData.count
    }

    private static func buildInfoDictionary(metadata: PDFMetadataOptions, existingInfo: String?) -> String {
        var fields: [String] = [
            "/Producer \(encodePDFString("Image to PDF \(AppConfig.version)"))"
        ]
        if let existingInfo {
            if let creation = extractLiteralStringValue(in: existingInfo, key: "/CreationDate") {
                fields.append("/CreationDate \(creation)")
            }
            if let mod = extractLiteralStringValue(in: existingInfo, key: "/ModDate") {
                fields.append("/ModDate \(mod)")
            }
        }
        let title = metadata.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { fields.append("/Title \(encodePDFString(title))") }
        let author = metadata.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty { fields.append("/Author \(encodePDFString(author))") }
        let subject = metadata.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if !subject.isEmpty { fields.append("/Subject \(encodePDFString(subject))") }
        let keywords = metadata.keywords
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        if !keywords.isEmpty { fields.append("/Keywords \(encodePDFString(keywords))") }
        return "<< \(fields.joined(separator: " ")) >>"
    }

    private static func extractLiteralStringValue(in dict: String, key: String) -> String? {
        guard let keyRange = dict.range(of: key),
              let open = dict[keyRange.upperBound...].firstIndex(of: "(") else { return nil }
        var idx = dict.index(after: open)
        var depth = 1
        var escaped = false
        while idx < dict.endIndex {
            let ch = dict[idx]
            if escaped {
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
                if depth == 0 {
                    return String(dict[open...idx])
                }
            }
            idx = dict.index(after: idx)
        }
        return nil
    }

    /// Encodes Unicode text as PDF UTF-16BE hex string `<FEFF...>` for full Japanese & ASCII fidelity.
    private static func encodePDFString(_ string: String) -> String {
        var hex = "<FEFF"
        for unit in string.utf16 {
            hex += String(format: "%04X", unit)
        }
        hex += ">"
        return hex
    }

    private static func findStartXref(in data: Data) throws -> Int {
        let tailCount = min(data.count, 1024)
        let tailSlice = data.suffix(tailCount)
        let tail = String(decoding: tailSlice, as: UTF8.self)
        guard let range = tail.range(of: "startxref", options: .backwards) else {
            throw ConversionError.writeFailed("startxrefが見つかりません")
        }
        let after = tail[range.upperBound...]
            .split(whereSeparator: { $0.isWhitespace })
            .first
        guard let numStr = after, let offset = Int(numStr) else {
            throw ConversionError.writeFailed("startxref値が不正です")
        }
        return offset
    }

    private static func parseXrefAndTrailer(in data: Data, startXref: Int) throws -> ([Int: Int], String) {
        guard startXref >= 0, startXref < data.count else {
            throw ConversionError.writeFailed("xref位置が範囲外です")
        }
        let slice = data[startXref..<data.count]
        let text = String(decoding: slice, as: UTF8.self)
        guard let trailerRange = text.range(of: "trailer") else {
            throw ConversionError.writeFailed("trailerが見つかりません")
        }
        let xrefPart = text[..<trailerRange.lowerBound]
        let trailerPart = String(text[trailerRange.upperBound...])

        var offsets: [Int: Int] = [:]
        let lines = xrefPart.split(whereSeparator: \.isNewline).map(String.init)
        var i = 0
        if i < lines.count, lines[i].trimmingCharacters(in: .whitespaces) == "xref" {
            i += 1
        }
        while i < lines.count {
            let headerParts = lines[i].split(whereSeparator: \.isWhitespace)
            guard headerParts.count == 2,
                  let startObj = Int(headerParts[0]),
                  let count = Int(headerParts[1]) else {
                i += 1
                continue
            }
            i += 1
            for idx in 0..<count where i < lines.count {
                let entryLine = lines[i]
                i += 1
                let fields = entryLine.split(whereSeparator: \.isWhitespace)
                if fields.count >= 3, fields[2] == "n", let off = Int(fields[0]) {
                    offsets[startObj + idx] = off
                }
            }
        }
        return (offsets, trailerPart)
    }

    private static func readObjectDictionary(in data: Data, objNum: Int, xref: [Int: Int]) -> String? {
        guard let offset = xref[objNum], offset >= 0, offset < data.count else { return nil }
        let end = min(data.count, offset + 16384)
        let text = String(decoding: data[offset..<end], as: UTF8.self)
        if let endObjRange = text.range(of: "endobj") {
            return String(text[..<endObjRange.lowerBound])
        }
        return text
    }

    private static func collectLeafPageRefs(in data: Data, pagesObjNum: Int, xref: [Int: Int]) -> [Int] {
        guard let body = readObjectDictionary(in: data, objNum: pagesObjNum, xref: xref) else {
            return []
        }
        guard let kidsRange = body.range(of: "/Kids"),
              let openBracket = body[kidsRange.upperBound...].firstIndex(of: "["),
              let closeBracket = body[openBracket...].firstIndex(of: "]") else {
            return []
        }
        let kidsContent = String(body[body.index(after: openBracket)..<closeBracket])
        let refs = extractObjRefs(from: kidsContent)

        var result: [Int] = []
        for childRef in refs {
            guard let childBody = readObjectDictionary(in: data, objNum: childRef, xref: xref) else {
                continue
            }
            if childBody.contains("/Type /Pages") || childBody.contains("/Kids") {
                result.append(contentsOf: collectLeafPageRefs(in: data, pagesObjNum: childRef, xref: xref))
            } else {
                result.append(childRef)
            }
        }
        return result
    }

    private static func extractObjRefs(from text: String) -> [Int] {
        let tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var refs: [Int] = []
        var i = 0
        while i + 2 < tokens.count {
            if let num = Int(tokens[i]), Int(tokens[i + 1]) != nil, tokens[i + 2] == "R" {
                refs.append(num)
                i += 3
            } else {
                i += 1
            }
        }
        return refs
    }

    private static func parseObjectRef(in text: String, key: String) -> Int? {
        guard let range = text.range(of: key) else { return nil }
        let tokens = text[range.upperBound...].split(whereSeparator: \.isWhitespace).prefix(3).map(String.init)
        guard tokens.count >= 3, tokens[2] == "R", let num = Int(tokens[0]) else { return nil }
        return num
    }

    private static func parseInt(in text: String, key: String) -> Int? {
        guard let range = text.range(of: key) else { return nil }
        let token = text[range.upperBound...].split(whereSeparator: \.isWhitespace).first
        return token.flatMap { Int($0) }
    }

    private static func extractIDArray(from trailer: String) -> String? {
        guard let idRange = trailer.range(of: "/ID"),
              let open = trailer[idRange.upperBound...].firstIndex(of: "["),
              let close = trailer[open...].firstIndex(of: "]") else {
            return nil
        }
        return String(trailer[open...close])
    }
}
