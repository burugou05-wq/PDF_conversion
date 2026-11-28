import AppKit
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

public enum ConversionError: LocalizedError, Sendable {
    case cancelled
    case noInputs
    case invalidExtension
    case outputMatchesInput
    case missingOutputDirectory
    case outputAlreadyExists(URL)
    case noConvertiblePages(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            return "変換をキャンセルしました"
        case .noInputs:
            return "画像を追加してください"
        case .invalidExtension:
            return "出力ファイルの拡張子は.pdfにしてください"
        case .outputMatchesInput:
            return "入力ファイルと出力先が同じです"
        case .missingOutputDirectory:
            return "出力先フォルダが存在しません"
        case let .outputAlreadyExists(url):
            return "出力ファイルが存在します: \(url.path)"
        case let .noConvertiblePages(details):
            return details.isEmpty ? "変換できる画像がありません" : "変換できる画像がありません\n\(details)"
        case let .writeFailed(reason):
            return "PDFの書き込みに失敗しました: \(reason)"
        }
    }
}

public struct PageLayout: Equatable, Sendable {
    public let pageWidthPt: Double
    public let pageHeightPt: Double
    public let imageWidthPt: Double
    public let imageHeightPt: Double
}

private struct PreparedImagePage {
    let image: CGImage
    let layout: PageLayout
    let offset: (x: Double, y: Double)
}

private enum PreparedInput {
    case imagePages([PreparedImagePage])
    case existingPDF(CGPDFDocument)
    case skipped(SkippedFile)
    case fatal(Error)
}

private final class BatchBuffer<T>: @unchecked Sendable {
    var items: [T?]
    init(count: Int) {
        self.items = Array(repeating: nil, count: count)
    }
}

public enum PDFConversionEngine {
    public static func pageGeometry(
        pixelWidth: Int,
        pixelHeight: Int,
        dpi: (horizontal: Double, vertical: Double),
        options: ConversionOptions
    ) -> PageLayout {
        let validH = (dpi.horizontal.isFinite && (1.0...10000.0).contains(dpi.horizontal)) ? dpi.horizontal : options.defaultDpi
        let validV = (dpi.vertical.isFinite && (1.0...10000.0).contains(dpi.vertical)) ? dpi.vertical : options.defaultDpi

        let imageWidthPt = Double(pixelWidth) * 72.0 / validH
        let imageHeightPt = Double(pixelHeight) * 72.0 / validV
        let marginPt = options.marginMm * ConversionOptions.mmToPoints

        guard let pageMm = options.resolvedPageSizeMm() else {
            return PageLayout(
                pageWidthPt: imageWidthPt + marginPt * 2.0,
                pageHeightPt: imageHeightPt + marginPt * 2.0,
                imageWidthPt: imageWidthPt,
                imageHeightPt: imageHeightPt
            )
        }

        var pageWidthPt = pageMm.width * ConversionOptions.mmToPoints
        var pageHeightPt = pageMm.height * ConversionOptions.mmToPoints

        if options.autoRotate, (imageWidthPt > imageHeightPt) != (pageWidthPt > pageHeightPt) {
            swap(&pageWidthPt, &pageHeightPt)
        }

        var scale = min(
            (pageWidthPt - marginPt * 2.0) / imageWidthPt,
            (pageHeightPt - marginPt * 2.0) / imageHeightPt
        )
        if !options.fitToPage {
            scale = min(1.0, scale)
        }

        return PageLayout(
            pageWidthPt: pageWidthPt,
            pageHeightPt: pageHeightPt,
            imageWidthPt: imageWidthPt * scale,
            imageHeightPt: imageHeightPt * scale
        )
    }

    public static func imageOffset(layout: PageLayout, options: ConversionOptions) -> (x: Double, y: Double) {
        let marginPt = options.marginMm * ConversionOptions.mmToPoints
        switch options.alignment {
        case .topLeft:
            return (marginPt, layout.pageHeightPt - marginPt - layout.imageHeightPt)
        case .top:
            return ((layout.pageWidthPt - layout.imageWidthPt) / 2.0, layout.pageHeightPt - marginPt - layout.imageHeightPt)
        case .center:
            return ((layout.pageWidthPt - layout.imageWidthPt) / 2.0, (layout.pageHeightPt - layout.imageHeightPt) / 2.0)
        }
    }

    public static func convertToPDF(
        inputURLs: [URL],
        outputURL: URL,
        options: ConversionOptions = ConversionOptions(),
        overwrite: Bool = false,
        isCancelled: @Sendable () -> Bool = { Task.isCancelled },
        onProgress: @Sendable (Int) -> Void = { _ in }
    ) throws -> ConversionResult {
        try options.validate()
        let resolvedInputs = inputURLs.map { $0.standardizedFileURL.resolvingSymlinksInPath() }
        let resolvedOutput = outputURL.standardizedFileURL

        guard !resolvedInputs.isEmpty else { throw ConversionError.noInputs }
        guard resolvedOutput.pathExtension.lowercased() == "pdf" else { throw ConversionError.invalidExtension }
        guard !resolvedInputs.contains(resolvedOutput) else { throw ConversionError.outputMatchesInput }

        let outputParent = resolvedOutput.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: outputParent.path, isDirectory: &isDir), isDir.boolValue else {
            throw ConversionError.missingOutputDirectory
        }
        if FileManager.default.fileExists(atPath: resolvedOutput.path) && !overwrite {
            throw ConversionError.outputAlreadyExists(resolvedOutput)
        }

        let fm = FileManager.default
        let stagingURL = outputParent.appendingPathComponent(".img2pdf-\(UUID().uuidString).tmp")
        var stagingCleanNeeded = true
        defer {
            if stagingCleanNeeded {
                try? fm.removeItem(at: stagingURL)
            }
        }

        var defaultBox = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let pdfContext = CGContext(stagingURL as CFURL, mediaBox: &defaultBox, nil) else {
            throw ConversionError.writeFailed("PDFコンテキストを作成できません")
        }

        var skipped: [SkippedFile] = []
        var outlineEntries: [PDFOutlineTarget] = []
        var totalPages = 0
        var pdfClosed = false

        // Single-pass streaming write with bounded 4-item parallel image decoding.
        // Avoids buffering all PDFs in RAM and completely removes PDFDocument.write double-compression.
        let batchSize = 4
        var batchStart = 0
        while batchStart < resolvedInputs.count {
            if isCancelled() {
                pdfContext.closePDF()
                pdfClosed = true
                throw ConversionError.cancelled
            }

            let batchEnd = min(batchStart + batchSize, resolvedInputs.count)
            let batchCount = batchEnd - batchStart
            let currentBatchStart = batchStart
            let batchBuffer = BatchBuffer<PreparedInput>(count: batchCount)

            DispatchQueue.concurrentPerform(iterations: batchCount) { offset in
                if isCancelled() {
                    batchBuffer.items[offset] = .fatal(ConversionError.cancelled)
                    return
                }
                let inputURL = resolvedInputs[currentBatchStart + offset]
                batchBuffer.items[offset] = autoreleasepool {
                    prepareInput(at: inputURL, options: options, isCancelled: isCancelled)
                }
            }

            for offset in 0..<batchCount {
                if isCancelled() {
                    pdfContext.closePDF()
                    pdfClosed = true
                    throw ConversionError.cancelled
                }

                let inputURL = resolvedInputs[currentBatchStart + offset]
                let prepared = batchBuffer.items[offset]
                batchBuffer.items[offset] = nil

                switch prepared {
                case let .fatal(error):
                    pdfContext.closePDF()
                    pdfClosed = true
                    throw error
                case let .skipped(item):
                    skipped.append(item)
                case let .imagePages(pages):
                    let startPage = totalPages
                    var firstPageHeight = 0.0
                    for (pageIdx, page) in pages.enumerated() {
                        if isCancelled() {
                            pdfContext.closePDF()
                            pdfClosed = true
                            throw ConversionError.cancelled
                        }
                        if pageIdx == 0 { firstPageHeight = page.layout.pageHeightPt }
                        var pageBox = CGRect(x: 0, y: 0, width: page.layout.pageWidthPt, height: page.layout.pageHeightPt)
                        let boxData = Data(bytes: &pageBox, count: MemoryLayout<CGRect>.size) as CFData
                        pdfContext.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
                        pdfContext.saveGState()
                        pdfContext.interpolationQuality = .high
                        let drawRect = CGRect(
                            x: page.offset.x,
                            y: page.offset.y,
                            width: page.layout.imageWidthPt,
                            height: page.layout.imageHeightPt
                        )
                        pdfContext.draw(page.image, in: drawRect)
                        pdfContext.restoreGState()
                        pdfContext.endPDFPage()
                        totalPages += 1
                    }
                    let added = totalPages - startPage
                    if options.outline && added > 0 {
                        let title = added == 1 ? inputURL.lastPathComponent : "\(inputURL.lastPathComponent) (\(added)ページ)"
                        outlineEntries.append(PDFOutlineTarget(title: title, pageIndex: startPage, pageHeightPt: firstPageHeight))
                    }
                case let .existingPDF(cgDoc):
                    let startPage = totalPages
                    var firstPageHeight = 0.0
                    let pageCount = cgDoc.numberOfPages
                    for pageNum in 1...pageCount {
                        if isCancelled() {
                            pdfContext.closePDF()
                            pdfClosed = true
                            throw ConversionError.cancelled
                        }
                        guard let pdfPage = cgDoc.page(at: pageNum) else { continue }
                        let rawBox = pdfPage.getBoxRect(.mediaBox)
                        let rot = pdfPage.rotationAngle
                        let swapAxes = (rot == 90 || rot == 270 || rot == -90 || rot == -270)
                        var pageBox = CGRect(
                            x: 0,
                            y: 0,
                            width: swapAxes ? rawBox.height : rawBox.width,
                            height: swapAxes ? rawBox.width : rawBox.height
                        )
                        if pageNum == 1 { firstPageHeight = Double(pageBox.height) }
                        let boxData = Data(bytes: &pageBox, count: MemoryLayout<CGRect>.size) as CFData
                        pdfContext.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
                        pdfContext.saveGState()
                        let transform = pdfPage.getDrawingTransform(.mediaBox, rect: pageBox, rotate: 0, preserveAspectRatio: true)
                        pdfContext.concatenate(transform)
                        pdfContext.drawPDFPage(pdfPage)
                        pdfContext.restoreGState()
                        pdfContext.endPDFPage()
                        totalPages += 1
                    }
                    let added = totalPages - startPage
                    if options.outline && added > 0 {
                        let title = added == 1 ? inputURL.lastPathComponent : "\(inputURL.lastPathComponent) (\(added)ページ)"
                        outlineEntries.append(PDFOutlineTarget(title: title, pageIndex: startPage, pageHeightPt: firstPageHeight))
                    }
                case nil:
                    break
                }

                let processedCount = batchStart + offset + 1
                let percent = Int((Double(processedCount) / Double(resolvedInputs.count) * 98.0).rounded())
                onProgress(percent)
            }

            batchStart = batchEnd
        }

        if !pdfClosed {
            pdfContext.closePDF()
        }

        guard totalPages > 0 else {
            let details = skipped.prefix(5).map { "\($0.url.lastPathComponent): \($0.reason)" }.joined(separator: "\n")
            throw ConversionError.noConvertiblePages(details)
        }

        if isCancelled() { throw ConversionError.cancelled }

        try PDFIncrementalPatcher.patch(
            pdfURL: stagingURL,
            metadata: options.metadata,
            outlines: options.outline ? outlineEntries : []
        )

        if isCancelled() { throw ConversionError.cancelled }

        try publishStagingFile(stagingURL: stagingURL, destinationURL: resolvedOutput, overwrite: overwrite)
        stagingCleanNeeded = false

        let attrs = try fm.attributesOfItem(atPath: resolvedOutput.path)
        let outputSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        onProgress(100)

        return ConversionResult(
            outputURL: resolvedOutput,
            pageCount: totalPages,
            skipped: skipped,
            outputSizeBytes: outputSize
        )
    }

    private static func prepareInput(
        at url: URL,
        options: ConversionOptions,
        isCancelled: @Sendable () -> Bool
    ) -> PreparedInput {
        do {
            if url.pathExtension.lowercased() == "pdf" {
                let doc = try loadExistingPDF(at: url, isCancelled: isCancelled)
                return .existingPDF(doc)
            }
            let pages = try prepareImagePages(sourceURL: url, options: options, isCancelled: isCancelled)
            return .imagePages(pages)
        } catch ConversionError.cancelled {
            return .fatal(ConversionError.cancelled)
        } catch {
            if isResourceError(error) {
                return .fatal(error)
            }
            AppLogger.shared.warning("Skipped \(url.path): \(error.localizedDescription)")
            return .skipped(SkippedFile(url: url, reason: error.localizedDescription))
        }
    }

    private static func loadExistingPDF(at url: URL, isCancelled: @Sendable () -> Bool) throws -> CGPDFDocument {
        if isCancelled() { throw ConversionError.cancelled }
        guard let doc = CGPDFDocument(url as CFURL) else {
            throw InspectionError.unreadablePDF
        }
        if doc.isEncrypted {
            if !doc.unlockWithPassword("") {
                throw InspectionError.encryptedPDF
            }
        }
        guard doc.numberOfPages > 0 else {
            throw InspectionError.emptyPDF
        }
        return doc
    }

    private static func prepareImagePages(
        sourceURL: URL,
        options: ConversionOptions,
        isCancelled: @Sendable () -> Bool
    ) throws -> [PreparedImagePage] {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, sourceOpts as CFDictionary) else {
            throw InspectionError.unreadableImage(sourceURL.lastPathComponent)
        }
        let rawCount = CGImageSourceGetCount(source)
        guard rawCount > 0 else {
            throw InspectionError.unreadableImage(sourceURL.lastPathComponent)
        }
        let typeIdentifier = CGImageSourceGetType(source) as String?
        let frameCount = (typeIdentifier == "public.mpo-image") ? 1 : rawCount

        var pages: [PreparedImagePage] = []
        pages.reserveCapacity(frameCount)

        for frameIndex in 0..<frameCount {
            if isCancelled() { throw ConversionError.cancelled }

            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, frameIndex, nil) as? [CFString: Any],
                  let rawImage = CGImageSourceCreateImageAtIndex(source, frameIndex, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                throw InspectionError.unreadableImage(sourceURL.lastPathComponent)
            }

            let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
            var dpi = ImageInspectionEngine.resolveDPI(
                properties: properties,
                typeIdentifier: typeIdentifier,
                defaultDpi: options.defaultDpi
            )
            if (5...8).contains(orientation) {
                dpi = DpiInfo(horizontal: dpi.vertical, vertical: dpi.horizontal, source: dpi.source, usedDefault: dpi.usedDefault)
            }

            let orientedImage = try applyOrientation(rawImage, orientation: orientation)
            let layout = pageGeometry(
                pixelWidth: orientedImage.width,
                pixelHeight: orientedImage.height,
                dpi: (dpi.horizontal, dpi.vertical),
                options: options
            )
            let offset = imageOffset(layout: layout, options: options)
            let preparedImage = try prepareImageForPDF(orientedImage, layout: layout, options: options)
            pages.append(PreparedImagePage(image: preparedImage, layout: layout, offset: offset))
        }

        return pages
    }

    private static func prepareImageForPDF(
        _ image: CGImage,
        layout: PageLayout,
        options: ConversionOptions
    ) throws -> CGImage {
        let hasAlpha = imageHasAlpha(image)
        let isCMYK = image.colorSpace?.model == .cmyk

        var working = image

        if hasAlpha || isCMYK || working.colorSpace == nil {
            working = try flattenOrConvertToRGB(working, background: options.background)
        }

        if options.quality == .compact {
            let maxW = max(1, Int((layout.imageWidthPt / 72.0 * Double(options.compactDpi)).rounded()))
            let maxH = max(1, Int((layout.imageHeightPt / 72.0 * Double(options.compactDpi)).rounded()))
            let scale = min(1.0, min(Double(maxW) / Double(working.width), Double(maxH) / Double(working.height)))
            let targetW = max(1, Int((Double(working.width) * scale).rounded()))
            let targetH = max(1, Int((Double(working.height) * scale).rounded()))

            if targetW < working.width || targetH < working.height {
                working = try downsampleImage(working, width: targetW, height: targetH)
            }
            if let reencoded = reencodeAsJPEG(working, quality: Double(options.jpegQuality) / 100.0) {
                working = reencoded
            }
        }

        return working
    }

    private static func imageHasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            return true
        }
    }

    private static func applyOrientation(_ image: CGImage, orientation: Int) throws -> CGImage {
        guard (2...8).contains(orientation) else { return image }

        let width = image.width
        let height = image.height
        let swapAxes = (5...8).contains(orientation)
        let targetWidth = swapAxes ? height : width
        let targetHeight = swapAxes ? width : height

        let colorSpace = compatibleColorSpace(for: image)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return image
        }

        var transform = CGAffineTransform.identity
        let w = CGFloat(width)
        let h = CGFloat(height)
        switch orientation {
        case 2:
            transform = CGAffineTransform(translationX: w, y: 0).scaledBy(x: -1, y: 1)
        case 3:
            transform = CGAffineTransform(translationX: w, y: h).rotated(by: .pi)
        case 4:
            transform = CGAffineTransform(translationX: 0, y: h).scaledBy(x: 1, y: -1)
        case 5:
            transform = CGAffineTransform(translationX: h, y: w).scaledBy(x: -1, y: 1).rotated(by: -.pi / 2)
        case 6:
            transform = CGAffineTransform(translationX: 0, y: w).rotated(by: -.pi / 2)
        case 7:
            transform = CGAffineTransform(translationX: 0, y: 0).scaledBy(x: -1, y: 1).rotated(by: .pi / 2)
        case 8:
            transform = CGAffineTransform(translationX: h, y: 0).rotated(by: .pi / 2)
        default:
            break
        }

        ctx.concatenate(transform)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    private static func flattenOrConvertToRGB(_ image: CGImage, background: TransparencyBackground) throws -> CGImage {
        let targetSpace = compatibleColorSpace(for: image)
        let rgb = background.rgbBytes
        guard let ctx = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: targetSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return image
        }
        ctx.setFillColor(
            CGColor(
                srgbRed: CGFloat(rgb.r) / 255.0,
                green: CGFloat(rgb.g) / 255.0,
                blue: CGFloat(rgb.b) / 255.0,
                alpha: 1.0
            )
        )
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage() ?? image
    }

    private static func downsampleImage(_ image: CGImage, width: Int, height: Int) throws -> CGImage {
        let colorSpace = compatibleColorSpace(for: image)
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage() ?? image
    }

    private static func reencodeAsJPEG(_ image: CGImage, quality: Double) -> CGImage? {
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest),
              let provider = CGDataProvider(data: mutableData as CFData) else {
            return nil
        }
        return CGImage(
            jpegDataProviderSource: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private static func compatibleColorSpace(for image: CGImage) -> CGColorSpace {
        if let cs = image.colorSpace, cs.model == .rgb {
            return cs
        }
        return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }

    private static func publishStagingFile(stagingURL: URL, destinationURL: URL, overwrite: Bool) throws {
        if overwrite {
            _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: stagingURL)
            return
        }
        // Atomic no-clobber publish on POSIX via hard link, matching image_processor.py.
        let result = stagingURL.path.withCString { src in
            destinationURL.path.withCString { dst in
                link(src, dst)
            }
        }
        if result != 0 {
            let err = errno
            if err == EEXIST {
                throw ConversionError.outputAlreadyExists(destinationURL)
            }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }
        try? FileManager.default.removeItem(at: stagingURL)
    }

    private static func isResourceError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain {
            let critical: Set<Int32> = [ENOSPC, EACCES, EPERM, EROFS, EMFILE, ENFILE, EIO]
            return critical.contains(Int32(nsError.code))
        }
        return false
    }
}
