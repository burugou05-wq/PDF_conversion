import AppKit
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import PDFConversionCore

@Suite("PDFConversionCore Tests")
struct PDFConversionCoreTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PDFConversionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createImage(
        in dir: URL,
        named name: String,
        width: Int = 600,
        height: Int = 900,
        color: NSColor = .red,
        type: UTType = .png,
        dpi: Int? = nil,
        orientation: Int? = nil,
        alpha: Bool = false
    ) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let bitmapInfo = alpha
            ? CGImageAlphaInfo.premultipliedLast.rawValue
            : CGImageAlphaInfo.noneSkipLast.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        if !alpha {
            ctx.setFillColor(color.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        } else {
            ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let cgImage = ctx.makeImage()!
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        var props: [CFString: Any] = [:]
        if let dpi {
            props[kCGImagePropertyDPIWidth] = dpi
            props[kCGImagePropertyDPIHeight] = dpi
        }
        if let orientation {
            props[kCGImagePropertyOrientation] = orientation
        }
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    private func createMultiFrameTIFF(in dir: URL, named name: String, sizes: [(Int, Int)]) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, sizes.count, nil))
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        for (w, h) in sizes {
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )!
            ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        }
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    private func createBlankPDF(in dir: URL, named name: String, pages: Int = 2, widthPt: CGFloat = 200, heightPt: CGFloat = 300) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: widthPt, height: heightPt)
        let ctx = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<pages {
            ctx.beginPDFPage(nil)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    @Test("Natural sort handles numbers and Unicode digit lookalikes")
    func naturalSortAndUnicodeDigitLookalikes() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        for name in ["image10.png", "image2.png", "IMAGE1.JPG", "a².jpg", "a2.jpg"] {
            FileManager.default.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data())
        }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("subdir.png"), withIntermediateDirectories: true)

        let sorted = FileDiscovery.listSupportedFiles(in: dir, sortMode: .number).map(\.lastPathComponent)
        #expect(sorted == ["a2.jpg", "a².jpg", "IMAGE1.JPG", "image2.png", "image10.png"])
    }

    @Test("FileCollection deduplicates and preserves move order")
    func fileCollectionDeduplicateAndMove() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let a = try createImage(in: dir, named: "a.png", width: 20, height: 20)
        let b = try createImage(in: dir, named: "b.png", width: 20, height: 20)
        let c = try createImage(in: dir, named: "c.png", width: 20, height: 20)

        let model = FileCollection()
        let added = model.add(urls: [c, a, b, dir], sortMode: .name)
        #expect(added == 3)
        #expect(model.lastDuplicateCount == 3)
        #expect(model.items.map(\.name) == ["a.png", "b.png", "c.png"])

        let bID = model.items[1].id
        let cID = model.items[2].id
        model.move(ids: [bID, cID], direction: -1)
        #expect(model.items.map(\.name) == ["b.png", "c.png", "a.png"])

        model.moveToBoundary(ids: [model.items[2].id], toTop: true)
        #expect(model.items.map(\.name) == ["a.png", "b.png", "c.png"])
    }

    @Test("Named paper sizes and landscape auto-rotation")
    func namedPaperSizesAndAutoRotation() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let portrait = try createImage(in: dir, named: "p.png", width: 300, height: 400)
        let outA4 = dir.appendingPathComponent("a4.pdf")
        let resA4 = try PDFConversionEngine.convertToPDF(
            inputURLs: [portrait],
            outputURL: outA4,
            options: ConversionOptions(pageSize: .a4, marginMm: 10)
        )
        #expect(resA4.pageCount == 1)
        let boxA4 = try #require(PDFDocument(url: outA4)?.page(at: 0)?.bounds(for: .mediaBox))
        #expect(abs(Double(boxA4.width) / ConversionOptions.mmToPoints - 210.0) < 0.1)
        #expect(abs(Double(boxA4.height) / ConversionOptions.mmToPoints - 297.0) < 0.1)

        let landscape = try createImage(in: dir, named: "l.jpg", width: 1000, height: 500, type: .jpeg)
        let outLand = dir.appendingPathComponent("land.pdf")
        _ = try PDFConversionEngine.convertToPDF(
            inputURLs: [landscape],
            outputURL: outLand,
            options: ConversionOptions(pageSize: .a4, autoRotate: true)
        )
        let boxLand = try #require(PDFDocument(url: outLand)?.page(at: 0)?.bounds(for: .mediaBox))
        #expect(abs(Double(boxLand.width) / ConversionOptions.mmToPoints - 297.0) < 0.1)
        #expect(abs(Double(boxLand.height) / ConversionOptions.mmToPoints - 210.0) < 0.1)

        // Verify custom page size mediaBox
        let outCustom = dir.appendingPathComponent("custom.pdf")
        _ = try PDFConversionEngine.convertToPDF(
            inputURLs: [portrait],
            outputURL: outCustom,
            options: ConversionOptions(pageSize: .custom, customPageWidthMm: 120, customPageHeightMm: 180)
        )
        let boxCustom = try #require(PDFDocument(url: outCustom)?.page(at: 0)?.bounds(for: .mediaBox))
        #expect(abs(Double(boxCustom.width) / ConversionOptions.mmToPoints - 120.0) < 0.1)
        #expect(abs(Double(boxCustom.height) / ConversionOptions.mmToPoints - 180.0) < 0.1)
    }

    @Test("Fit-to-page and top-left alignment geometry")
    func fitToPageAndAlignment() {
        let layout = PDFConversionEngine.pageGeometry(
            pixelWidth: 100,
            pixelHeight: 150,
            dpi: (300, 300),
            options: ConversionOptions(pageSize: .a4, marginMm: 10, fitToPage: true)
        )
        #expect(layout.imageWidthPt > 24.0)
        #expect(layout.imageHeightPt <= layout.pageHeightPt - 20.0 * ConversionOptions.mmToPoints + 1e-4)

        let offsetTopLeft = PDFConversionEngine.imageOffset(
            layout: PageLayout(pageWidthPt: 595, pageHeightPt: 842, imageWidthPt: 100, imageHeightPt: 200),
            options: ConversionOptions(pageSize: .a4, marginMm: 10, alignment: .topLeft)
        )
        #expect(abs(offsetTopLeft.x - 10.0 * ConversionOptions.mmToPoints) < 0.01)
        #expect(abs(offsetTopLeft.y - (842.0 - 10.0 * ConversionOptions.mmToPoints - 200.0)) < 0.01)
    }

    @Test("Multi-frame TIFF, outline bookmarks, and PDF metadata")
    func multiFrameTiffAndOutlineAndMetadata() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = try createImage(in: dir, named: "first.png", width: 40, height: 40)
        let multi = try createMultiFrameTIFF(in: dir, named: "multi.tiff", sizes: [(50, 70), (80, 40), (60, 60)])
        let output = dir.appendingPathComponent("merged.pdf")

        let result = try PDFConversionEngine.convertToPDF(
            inputURLs: [first, multi],
            outputURL: output,
            options: ConversionOptions(
                metadata: PDFMetadataOptions(title: "テスト題名", author: "作成者", subject: "件名", keywords: "k1, k2"),
                outline: true
            )
        )
        #expect(result.pageCount == 4)
        let doc = try #require(PDFDocument(url: output))
        #expect(doc.pageCount == 4)
        #expect(doc.outlineRoot?.numberOfChildren == 2)
        #expect(doc.outlineRoot?.child(at: 0)?.label == "first.png")
        #expect(doc.outlineRoot?.child(at: 1)?.label == "multi.tiff (3ページ)")
        #expect(doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "テスト題名")
        #expect(doc.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String == "作成者")
        #expect(doc.documentAttributes?[PDFDocumentAttribute.producerAttribute] as? String == "Image to PDF \(AppConfig.version)")
    }

    @Test("Incremental patcher handles multi-level Pages tree (150 pages) with outlines")
    func multiLevelPagesTreeWithOutlines() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let bigPDF = try createBlankPDF(in: dir, named: "many.pdf", pages: 150, widthPt: 210, heightPt: 297)
        let img = try createImage(in: dir, named: "tail.png", width: 40, height: 40)
        let output = dir.appendingPathComponent("tree.pdf")

        let result = try PDFConversionEngine.convertToPDF(
            inputURLs: [bigPDF, img],
            outputURL: output,
            options: ConversionOptions(
                metadata: PDFMetadataOptions(title: "大容量テスト"),
                outline: true
            )
        )
        #expect(result.pageCount == 151)
        let doc = try #require(PDFDocument(url: output))
        #expect(doc.pageCount == 151)
        #expect(doc.outlineRoot?.numberOfChildren == 2)
        #expect(doc.outlineRoot?.child(at: 0)?.label == "many.pdf (150ページ)")
        #expect(doc.outlineRoot?.child(at: 1)?.label == "tail.png")
        let secondDestPage = try #require(doc.outlineRoot?.child(at: 1)?.destination?.page)
        #expect(doc.index(for: secondDestPage) == 150)
    }

    @Test("EXIF orientation inspection and transparency flattening")
    func exifOrientationAndTransparencyFlattening() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let rotated = try createImage(in: dir, named: "rot.jpg", width: 80, height: 40, type: .jpeg, orientation: 6)
        let inspected = try ImageInspectionEngine.inspectImage(at: rotated)
        #expect(inspected.width == 40)
        #expect(inspected.height == 80)

        let alphaPng = try createImage(in: dir, named: "alpha.png", width: 40, height: 30, alpha: true)
        let output = dir.appendingPathComponent("alpha.pdf")
        let result = try PDFConversionEngine.convertToPDF(
            inputURLs: [alphaPng],
            outputURL: output,
            options: ConversionOptions(background: .black)
        )
        #expect(result.pageCount == 1)
    }

    @Test("PDF merging, broken file skipping, and no-clobber protection")
    func pdfMergingAndBrokenSkippingAndNoClobber() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let existingPDF = try createBlankPDF(in: dir, named: "doc.pdf", pages: 2, widthPt: 200, heightPt: 300)
        let broken = dir.appendingPathComponent("broken.jpg")
        try Data("not an image".utf8).write(to: broken)

        let output = dir.appendingPathComponent("out.pdf")
        let result = try PDFConversionEngine.convertToPDF(
            inputURLs: [broken, existingPDF],
            outputURL: output,
            options: ConversionOptions(pageSize: .a4)
        )
        #expect(result.pageCount == 2)
        #expect(result.skipped.map(\.url.lastPathComponent) == ["broken.jpg"])

        let page0 = try #require(PDFDocument(url: output)?.page(at: 0))
        #expect(abs(page0.bounds(for: .mediaBox).width - 200) < 0.1)

        #expect(throws: ConversionError.self) {
            try PDFConversionEngine.convertToPDF(inputURLs: [existingPDF], outputURL: output, overwrite: false)
        }
    }

    @Test("Cancellation preserves existing output file")
    func cancellationPreservesExistingOutput() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let img = try createImage(in: dir, named: "src.png", width: 40, height: 40)
        let output = dir.appendingPathComponent("keep.pdf")
        try Data("original-bytes".utf8).write(to: output)

        #expect(throws: ConversionError.self) {
            try PDFConversionEngine.convertToPDF(
                inputURLs: [img],
                outputURL: output,
                overwrite: true,
                isCancelled: { true }
            )
        }
        #expect(try Data(contentsOf: output) == Data("original-bytes".utf8))
    }

    @Test("Preset persistence and built-in preset protection")
    func presetStoreRoundTripAndBuiltInProtection() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("presets.json")
        let store = ConversionPresetStore(fileURL: storeURL)
        try store.save(name: "カスタムA", options: ConversionPresetOptions(pageSize: "A4", marginMm: 12))

        let reloaded = ConversionPresetStore(fileURL: storeURL)
        try reloaded.load()
        #expect(reloaded.customPresets.map(\.name) == ["カスタムA"])
        #expect(throws: PresetError.self) {
            try reloaded.save(name: "写真用", options: ConversionPresetOptions())
        }
        #expect(throws: PresetError.self) {
            try reloaded.delete(name: "提出書類用")
        }
    }

    @Test("Semantic version comparison for updates")
    func updateVersionComparison() {
        #expect(UpdateService.isVersion("2.3.4.0", newerThan: "2.3.3.2"))
        #expect(!UpdateService.isVersion("2.3.3.2", newerThan: "2.3.3.2"))
        #expect(!UpdateService.isVersion("2.3.3.1", newerThan: "2.3.3.2"))
    }

    @Test("Update parser ignores Windows-only .exe releases and selects only macOS .dmg")
    func updateParserRejectsExeAndRequiresMacDmg() throws {
        let windowsOnlyJSON = """
        {
          "tag_name": "v2.4.0.0",
          "html_url": "https://github.com/burugou05-wq/PDF_conversion/releases/tag/v2.4.0.0",
          "body": "Windows release",
          "assets": [
            {
              "name": "ImageToPDF-Setup-v2.4.0.0-Windows-x64.exe",
              "size": 100000000,
              "browser_download_url": "https://github.com/burugou05-wq/PDF_conversion/releases/download/v2.4.0.0/ImageToPDF-Setup-v2.4.0.0-Windows-x64.exe"
            }
          ]
        }
        """.data(using: .utf8)!
        #expect(try UpdateService.parseLatestRelease(data: windowsOnlyJSON, currentVersion: "2.3.3.2") == nil)

        let crossPlatformJSON = """
        {
          "tag_name": "v2.4.0.0",
          "html_url": "https://github.com/burugou05-wq/PDF_conversion/releases/tag/v2.4.0.0",
          "body": "Mac and Windows release",
          "assets": [
            {
              "name": "ImageToPDF-Setup-v2.4.0.0-Windows-x64.exe",
              "size": 100000000,
              "browser_download_url": "https://github.com/burugou05-wq/PDF_conversion/releases/download/v2.4.0.0/ImageToPDF-Setup-v2.4.0.0-Windows-x64.exe"
            },
            {
              "name": "ImageToPDF-v2.4.0.0-macOS-x86_64.dmg",
              "size": 1200000,
              "browser_download_url": "https://github.com/burugou05-wq/PDF_conversion/releases/download/v2.4.0.0/ImageToPDF-v2.4.0.0-macOS-x86_64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!
        let maybeParsed = try UpdateService.parseLatestRelease(data: crossPlatformJSON, currentVersion: "2.3.3.2")
        let parsed = try #require(maybeParsed)
        #expect(parsed.dmgAssetName == "ImageToPDF-v2.4.0.0-macOS-x86_64.dmg")
        #expect(!parsed.dmgAssetName.lowercased().hasSuffix(".exe"))

        let untrustedHostJSON = """
        {
          "tag_name": "v2.4.0.0",
          "assets": [
            {
              "name": "ImageToPDF-v2.4.0.0-macOS-x86_64.dmg",
              "size": 1200000,
              "browser_download_url": "https://evil.example.com/ImageToPDF-v2.4.0.0-macOS-x86_64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!
        #expect(try UpdateService.parseLatestRelease(data: untrustedHostJSON, currentVersion: "2.3.3.2") == nil)
    }
}
