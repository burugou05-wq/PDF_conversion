import AppKit
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

public enum InspectionError: LocalizedError, Sendable {
    case unreadableImage(String)
    case encryptedPDF
    case emptyPDF
    case unreadablePDF

    public var errorDescription: String? {
        switch self {
        case let .unreadableImage(name):
            return "画像を読み込めません: \(name)"
        case .encryptedPDF:
            return "パスワード付きPDFは結合できません"
        case .emptyPDF:
            return "ページのないPDFです"
        case .unreadablePDF:
            return "PDFを読み込めません"
        }
    }
}

public enum ImageInspectionEngine {
    public static func inspectFile(at url: URL, defaultDpi: Double = ConversionOptions.defaultDPI) throws -> FileInspection {
        if url.pathExtension.lowercased() == "pdf" {
            return .pdf(try inspectPDF(at: url))
        }
        return .image(try inspectImage(at: url, defaultDpi: defaultDpi))
    }

    public static func inspectPDF(at url: URL) throws -> PdfInspection {
        guard let doc = PDFDocument(url: url) else {
            throw InspectionError.unreadablePDF
        }
        if doc.isEncrypted || doc.isLocked {
            if !doc.unlock(withPassword: "") {
                throw InspectionError.encryptedPDF
            }
        }
        let count = doc.pageCount
        guard count > 0, let firstPage = doc.page(at: 0) else {
            throw InspectionError.emptyPDF
        }
        let box = firstPage.bounds(for: .mediaBox)
        let widthMm = Double(box.width) / ConversionOptions.mmToPoints
        let heightMm = Double(box.height) / ConversionOptions.mmToPoints
        return PdfInspection(pageCount: count, pageWidthMm: widthMm, pageHeightMm: heightMm)
    }

    public static func inspectImage(at url: URL, defaultDpi: Double = ConversionOptions.defaultDPI) throws -> ImageInspection {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts as CFDictionary) else {
            throw InspectionError.unreadableImage(url.lastPathComponent)
        }
        let rawCount = CGImageSourceGetCount(source)
        guard rawCount > 0 else {
            throw InspectionError.unreadableImage(url.lastPathComponent)
        }
        let typeIdentifier = CGImageSourceGetType(source) as String?
        let isMPO = typeIdentifier == "public.mpo-image"
        let frameCount = isMPO ? 1 : rawCount

        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw InspectionError.unreadableImage(url.lastPathComponent)
        }

        var width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        var height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        if width <= 0 || height <= 0 {
            if let cgImage = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) {
                width = cgImage.width
                height = cgImage.height
            } else {
                throw InspectionError.unreadableImage(url.lastPathComponent)
            }
        }

        var dpi = resolveDPI(properties: properties, typeIdentifier: typeIdentifier, defaultDpi: defaultDpi)
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if (5...8).contains(orientation) {
            swap(&width, &height)
            dpi = DpiInfo(horizontal: dpi.vertical, vertical: dpi.horizontal, source: dpi.source, usedDefault: dpi.usedDefault)
        }

        let iccDescription = resolveICCDescription(source: source, properties: properties)
        return ImageInspection(
            width: width,
            height: height,
            frameCount: frameCount,
            dpi: dpi,
            iccProfile: iccDescription
        )
    }

    public static func resolveDPI(
        properties: [CFString: Any],
        typeIdentifier: String?,
        defaultDpi: Double
    ) -> DpiInfo {
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let jfif = properties[kCGImagePropertyJFIFDictionary] as? [CFString: Any]
        let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]

        // TIFF resolution tags
        if typeIdentifier == UTType.tiff.identifier, let tiff {
            if let pair = resolutionFromTIFF(tiff) {
                return DpiInfo(horizontal: pair.0, vertical: pair.1, source: "TIFF解像度タグ")
            }
        }

        // Top-level ImageIO DPI properties
        if let h = (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue,
           let v = (properties[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue,
           isValidDPI(h), isValidDPI(v) {
            // Filter out synthesized (1, 1) TIFF DPI if resolution tags are absent
            let isSynthesizedTiffOne = typeIdentifier == UTType.tiff.identifier
                && h == 1.0 && v == 1.0
                && tiff?[kCGImagePropertyTIFFXResolution] == nil
                && tiff?[kCGImagePropertyTIFFYResolution] == nil
            if !isSynthesizedTiffOne {
                let sourceName: String
                if typeIdentifier == UTType.jpeg.identifier || jfif != nil {
                    sourceName = (exif != nil && (tiff?[kCGImagePropertyTIFFXResolution] != nil)) ? "EXIF解像度タグ" : "JPEG/JFIF"
                } else if typeIdentifier == UTType.png.identifier || png != nil {
                    sourceName = "PNG pHYs"
                } else if typeIdentifier == UTType.tiff.identifier {
                    sourceName = "TIFF解像度タグ"
                } else {
                    sourceName = "画像メタデータ"
                }
                return DpiInfo(horizontal: h, vertical: v, source: sourceName)
            }
        }

        if let tiff, let pair = resolutionFromTIFF(tiff) {
            return DpiInfo(horizontal: pair.0, vertical: pair.1, source: "EXIF解像度タグ")
        }

        let fallback = isValidDPI(defaultDpi) ? defaultDpi : ConversionOptions.defaultDPI
        let formatted = fallback.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", fallback)
            : String(format: "%g", fallback)
        return DpiInfo(horizontal: fallback, vertical: fallback, source: "既定値 (\(formatted) DPI)", usedDefault: true)
    }

    private static func resolutionFromTIFF(_ dict: [CFString: Any]) -> (Double, Double)? {
        guard let x = (dict[kCGImagePropertyTIFFXResolution] as? NSNumber)?.doubleValue,
              let y = (dict[kCGImagePropertyTIFFYResolution] as? NSNumber)?.doubleValue,
              x > 0, y > 0 else {
            return nil
        }
        let unit = (dict[kCGImagePropertyTIFFResolutionUnit] as? NSNumber)?.intValue ?? 2
        let multiplier: Double
        switch unit {
        case 2: multiplier = 1.0
        case 3: multiplier = 2.54
        default: return nil
        }
        let dx = x * multiplier
        let dy = y * multiplier
        guard isValidDPI(dx), isValidDPI(dy) else { return nil }
        return (dx, dy)
    }

    private static func isValidDPI(_ value: Double) -> Bool {
        value.isFinite && value >= 1.0 && value <= 10000.0
    }

    private static func resolveICCDescription(source: CGImageSource, properties: [CFString: Any]) -> String {
        let colorModel = properties[kCGImagePropertyColorModel] as? String
        let profileName = properties[kCGImagePropertyProfileName] as? String

        if let cgImage = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
           let colorSpace = cgImage.colorSpace {
            if let iccData = colorSpace.copyICCData() as Data?,
               let nsSpace = NSColorSpace(iccProfileData: iccData),
               let localized = nsSpace.localizedName, !localized.isEmpty {
                return "埋め込み: \(localized)"
            }
            if let profileName, !profileName.isEmpty {
                return "埋め込み: \(profileName)"
            }
            if let name = colorSpace.name as String?, name != CGColorSpace.sRGB as String {
                if name == CGColorSpace.displayP3 as String {
                    return "埋め込み: Display P3"
                }
                if name == CGColorSpace.adobeRGB1998 as String {
                    return "埋め込み: Adobe RGB (1998)"
                }
            }
        } else if let profileName, !profileName.isEmpty {
            return "埋め込み: \(profileName)"
        }

        if colorModel == (kCGImagePropertyColorModelCMYK as String) {
            return "なし（CMYKの色解釈は出力環境依存）"
        }
        return "なし（未タグのRGB画像はsRGBと仮定）"
    }

    public static func makeThumbnail(at url: URL, maxPixelSize: Int) -> NSImage? {
        if url.pathExtension.lowercased() == "pdf" {
            guard let doc = PDFDocument(url: url),
                  !doc.isEncrypted || doc.unlock(withPassword: ""),
                  let page = doc.page(at: 0) else {
                return nil
            }
            let target = CGSize(width: maxPixelSize, height: maxPixelSize)
            return page.thumbnail(of: target, for: .mediaBox)
        }

        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts as CFDictionary) else {
            return nil
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
    }
}
