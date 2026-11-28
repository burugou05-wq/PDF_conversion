import Foundation

public enum QualityMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case original
    case compact

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .original: return "元画質優先"
        case .compact: return "軽量化"
        }
    }
}

public enum PaperSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case original = ""
    case a4 = "A4"
    case a3 = "A3"
    case a5 = "A5"
    case b4 = "B4"
    case b5 = "B5"
    case letter = "Letter"
    case legal = "Legal"
    case postcard = "Postcard"
    case photoL = "L"
    case photo2L = "2L"
    case custom = "Custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .original: return "元のサイズ"
        case .a4: return "A4"
        case .a3: return "A3"
        case .a5: return "A5"
        case .b4: return "B4"
        case .b5: return "B5"
        case .letter: return "Letter"
        case .legal: return "Legal"
        case .postcard: return "はがき (100×148mm)"
        case .photoL: return "L判 (89×127mm)"
        case .photo2L: return "2L判 (127×178mm)"
        case .custom: return "カスタム…"
        }
    }

    public var dimensionsMm: (width: Double, height: Double)? {
        switch self {
        case .original, .custom: return nil
        case .a3: return (297.0, 420.0)
        case .a4: return (210.0, 297.0)
        case .a5: return (148.0, 210.0)
        case .b4: return (257.0, 364.0)
        case .b5: return (182.0, 257.0)
        case .letter: return (215.9, 279.4)
        case .legal: return (215.9, 355.6)
        case .postcard: return (100.0, 148.0)
        case .photoL: return (89.0, 127.0)
        case .photo2L: return (127.0, 178.0)
        }
    }
}

public enum PageAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case center
    case top
    case topLeft = "top-left"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .center: return "中央"
        case .top: return "上寄せ"
        case .topLeft: return "左上"
        }
    }
}

public enum TransparencyBackground: String, Codable, CaseIterable, Identifiable, Sendable {
    case white
    case black
    case gray

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .white: return "白"
        case .black: return "黒"
        case .gray: return "グレー"
        }
    }

    public var rgbBytes: (r: UInt8, g: UInt8, b: UInt8) {
        switch self {
        case .white: return (255, 255, 255)
        case .black: return (0, 0, 0)
        case .gray: return (180, 180, 180)
        }
    }
}

public enum FolderSortMode: Int, Codable, CaseIterable, Identifiable, Sendable {
    case name = 0
    case number = 1
    case date = 2

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .name: return "名前順"
        case .number: return "数字順"
        case .date: return "更新日時順"
        }
    }
}

public struct PDFMetadataOptions: Equatable, Codable, Sendable {
    public var title: String
    public var author: String
    public var subject: String
    public var keywords: String

    public init(title: String = "", author: String = "", subject: String = "", keywords: String = "") {
        self.title = title
        self.author = author
        self.subject = subject
        self.keywords = keywords
    }
}

public struct ConversionOptions: Equatable, Sendable {
    public static let defaultDPI: Double = 96.0
    public static let mmToPoints: Double = 72.0 / 25.4
    public static let minCustomPageMm: Double = 10.0
    public static let maxCustomPageMm: Double = 5000.0

    public var quality: QualityMode = .original
    public var pageSize: PaperSize = .original
    public var customPageWidthMm: Double = 100.0
    public var customPageHeightMm: Double = 148.0
    public var marginMm: Double = 0.0
    public var background: TransparencyBackground = .white
    public var autoRotate: Bool = true
    public var compactDpi: Int = 150
    public var jpegQuality: Int = 85
    public var defaultDpi: Double = defaultDPI
    public var fitToPage: Bool = false
    public var alignment: PageAlignment = .center
    public var metadata: PDFMetadataOptions = PDFMetadataOptions()
    public var outline: Bool = false

    public init(
        quality: QualityMode = .original,
        pageSize: PaperSize = .original,
        customPageWidthMm: Double = 100.0,
        customPageHeightMm: Double = 148.0,
        marginMm: Double = 0.0,
        background: TransparencyBackground = .white,
        autoRotate: Bool = true,
        compactDpi: Int = 150,
        jpegQuality: Int = 85,
        defaultDpi: Double = defaultDPI,
        fitToPage: Bool = false,
        alignment: PageAlignment = .center,
        metadata: PDFMetadataOptions = PDFMetadataOptions(),
        outline: Bool = false
    ) {
        self.quality = quality
        self.pageSize = pageSize
        self.customPageWidthMm = customPageWidthMm
        self.customPageHeightMm = customPageHeightMm
        self.marginMm = marginMm
        self.background = background
        self.autoRotate = autoRotate
        self.compactDpi = compactDpi
        self.jpegQuality = jpegQuality
        self.defaultDpi = defaultDpi
        self.fitToPage = fitToPage
        self.alignment = alignment
        self.metadata = metadata
        self.outline = outline
    }

    public func resolvedPageSizeMm() -> (width: Double, height: Double)? {
        switch pageSize {
        case .original:
            return nil
        case .custom:
            return (customPageWidthMm, customPageHeightMm)
        default:
            return pageSize.dimensionsMm
        }
    }

    public func validate() throws {
        if pageSize == .custom {
            guard customPageWidthMm.isFinite, customPageHeightMm.isFinite,
                  (Self.minCustomPageMm...Self.maxCustomPageMm).contains(customPageWidthMm),
                  (Self.minCustomPageMm...Self.maxCustomPageMm).contains(customPageHeightMm) else {
                throw ConversionValidationError("カスタム用紙は10〜5000 mmの範囲で指定してください。")
            }
        }
        guard marginMm.isFinite, (0.0...100.0).contains(marginMm) else {
            throw ConversionValidationError("余白は0〜100 mmで指定してください。")
        }
        if let pageMm = resolvedPageSizeMm(), marginMm * 2 >= min(pageMm.width, pageMm.height) {
            throw ConversionValidationError(
                pageSize == .custom ? "余白がカスタム用紙のサイズを超えています。" : "余白が用紙サイズを超えています。"
            )
        }
        guard (36...600).contains(compactDpi), (1...100).contains(jpegQuality) else {
            throw ConversionValidationError("軽量化の最大DPI (36〜600) または JPEG品質 (1〜100) が範囲外です。")
        }
        guard defaultDpi.isFinite, (1.0...10000.0).contains(defaultDpi) else {
            throw ConversionValidationError("DPI不明時の既定値は1〜10000で指定してください。")
        }
    }
}

public struct ConversionValidationError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct DpiInfo: Equatable, Sendable {
    public let horizontal: Double
    public let vertical: Double
    public let source: String
    public let usedDefault: Bool

    public init(horizontal: Double, vertical: Double, source: String, usedDefault: Bool = false) {
        self.horizontal = horizontal
        self.vertical = vertical
        self.source = source
        self.usedDefault = usedDefault
    }
}

public struct ImageInspection: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let frameCount: Int
    public let dpi: DpiInfo
    public let iccProfile: String

    public var physicalWidthMm: Double { Double(width) / dpi.horizontal * 25.4 }
    public var physicalHeightMm: Double { Double(height) / dpi.vertical * 25.4 }
}

public struct PdfInspection: Equatable, Sendable {
    public let pageCount: Int
    public let pageWidthMm: Double
    public let pageHeightMm: Double
}

public enum FileInspection: Equatable, Sendable {
    case image(ImageInspection)
    case pdf(PdfInspection)
}

public struct SkippedFile: Equatable, Identifiable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let reason: String

    public init(url: URL, reason: String) {
        self.url = url
        self.reason = reason
    }
}

public struct ConversionResult: Equatable, Sendable {
    public let outputURL: URL
    public let pageCount: Int
    public let skipped: [SkippedFile]
    public let outputSizeBytes: Int64

    public init(outputURL: URL, pageCount: Int, skipped: [SkippedFile], outputSizeBytes: Int64) {
        self.outputURL = outputURL
        self.pageCount = pageCount
        self.skipped = skipped
        self.outputSizeBytes = outputSizeBytes
    }
}
