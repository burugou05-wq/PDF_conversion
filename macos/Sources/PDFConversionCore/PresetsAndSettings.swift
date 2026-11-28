import Foundation

public struct ConversionPresetOptions: Codable, Equatable, Sendable {
    public var quality: String = "original"
    public var pageSize: String = ""
    public var customPageWidthMm: Double = 100
    public var customPageHeightMm: Double = 148
    public var marginMm: Double = 0
    public var defaultDpi: Double = 96
    public var background: String = "white"
    public var autoRotate: Bool = true
    public var fitToPage: Bool = false
    public var alignment: String = "center"
    public var openAfter: Bool = false
    public var outline: Bool = false
    public var compactDpi: Int = 150
    public var jpegQuality: Int = 85

    public init(
        quality: String = "original",
        pageSize: String = "",
        customPageWidthMm: Double = 100,
        customPageHeightMm: Double = 148,
        marginMm: Double = 0,
        defaultDpi: Double = 96,
        background: String = "white",
        autoRotate: Bool = true,
        fitToPage: Bool = false,
        alignment: String = "center",
        openAfter: Bool = false,
        outline: Bool = false,
        compactDpi: Int = 150,
        jpegQuality: Int = 85
    ) {
        self.quality = quality
        self.pageSize = pageSize
        self.customPageWidthMm = customPageWidthMm
        self.customPageHeightMm = customPageHeightMm
        self.marginMm = marginMm
        self.defaultDpi = defaultDpi
        self.background = background
        self.autoRotate = autoRotate
        self.fitToPage = fitToPage
        self.alignment = alignment
        self.openAfter = openAfter
        self.outline = outline
        self.compactDpi = compactDpi
        self.jpegQuality = jpegQuality
    }

    public func normalized() -> ConversionPresetOptions {
        let validPage = PaperSize(rawValue: pageSize) != nil ? pageSize : ""
        let width = clampOrFallback(customPageWidthMm, min: 10, max: 5000, fallback: 100)
        let height = clampOrFallback(customPageHeightMm, min: 10, max: 5000, fallback: 148)
        let minSide = Self.minimumPaperSideMm(pageSize: validPage, customWidthMm: width, customHeightMm: height)
        let rawMargin = clampOrFallback(marginMm, min: 0, max: 100, fallback: 0)
        let safeMargin = rawMargin * 2 >= minSide ? 0 : rawMargin

        return ConversionPresetOptions(
            quality: QualityMode(rawValue: quality) != nil ? quality : "original",
            pageSize: validPage,
            customPageWidthMm: width,
            customPageHeightMm: height,
            marginMm: safeMargin,
            defaultDpi: clampOrFallback(defaultDpi, min: 1, max: 10000, fallback: 96),
            background: TransparencyBackground(rawValue: background) != nil ? background : "white",
            autoRotate: autoRotate,
            fitToPage: fitToPage,
            alignment: PageAlignment(rawValue: alignment) != nil ? alignment : "center",
            openAfter: openAfter,
            outline: outline,
            compactDpi: (36...600).contains(compactDpi) ? compactDpi : 150,
            jpegQuality: (1...100).contains(jpegQuality) ? jpegQuality : 85
        )
    }

    public static func minimumPaperSideMm(pageSize: String, customWidthMm: Double, customHeightMm: Double) -> Double {
        guard let paper = PaperSize(rawValue: pageSize) else { return .infinity }
        if paper == .custom {
            return min(customWidthMm, customHeightMm)
        }
        guard let dims = paper.dimensionsMm else { return .infinity }
        return min(dims.width, dims.height)
    }

    private func clampOrFallback(_ value: Double, min: Double, max: Double, fallback: Double) -> Double {
        value.isFinite && value >= min && value <= max ? value : fallback
    }
}

public struct ConversionPreset: Codable, Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let options: ConversionPresetOptions
    public let isBuiltIn: Bool

    public var displayName: String {
        isBuiltIn ? "\(name)（標準）" : name
    }

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case options = "Options"
    }

    public init(name: String, options: ConversionPresetOptions, isBuiltIn: Bool = false) {
        self.name = name
        self.options = options
        self.isBuiltIn = isBuiltIn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.options = try container.decode(ConversionPresetOptions.self, forKey: .options)
        self.isBuiltIn = false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(options, forKey: .options)
    }
}

public enum PresetError: LocalizedError, Sendable {
    case invalidName(String)
    case builtInProtected(String)
    case duplicateName(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidName(msg), let .builtInProtected(msg), let .duplicateName(msg):
            return msg
        }
    }
}

public final class ConversionPresetStore {
    public static let maxNameLength = 60

    public static let builtIns: [ConversionPreset] = [
        ConversionPreset(
            name: "提出書類用",
            options: ConversionPresetOptions(pageSize: "A4", marginMm: 10, outline: true),
            isBuiltIn: true
        ),
        ConversionPreset(
            name: "写真用",
            options: ConversionPresetOptions(),
            isBuiltIn: true
        ),
        ConversionPreset(
            name: "メール添付用",
            options: ConversionPresetOptions(
                quality: "compact",
                pageSize: "A4",
                marginMm: 5,
                compactDpi: 120,
                jpegQuality: 75
            ),
            isBuiltIn: true
        ),
    ]

    private let fileURL: URL
    public private(set) var customPresets: [ConversionPreset] = []

    public var all: [ConversionPreset] {
        Self.builtIns + customPresets
    }

    public init(fileURL: URL = AppConfig.dataDirectory.appendingPathComponent("presets.json")) {
        self.fileURL = fileURL
    }

    public func load() throws {
        customPresets.removeAll()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let data = try Data(contentsOf: fileURL)
        let decoded = try JSONDecoder().decode([ConversionPreset].self, from: data)
        var seen = Set(Self.builtIns.map { $0.name.lowercased() })
        var loaded: [ConversionPreset] = []
        for item in decoded {
            guard let validName = try? validateName(item.name) else { continue }
            if seen.insert(validName.lowercased()).inserted {
                loaded.append(ConversionPreset(name: validName, options: item.options.normalized(), isBuiltIn: false))
            }
        }
        customPresets = loaded
    }

    @discardableResult
    public func save(name rawName: String, options: ConversionPresetOptions, overwrite: Bool = false) throws -> ConversionPreset {
        let name = try validateName(rawName)
        if Self.builtIns.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            throw PresetError.builtInProtected("標準プリセットと同じ名前では保存できません。別の名前を付けてください。")
        }
        let existingIndex = customPresets.firstIndex { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        if existingIndex != nil && !overwrite {
            throw PresetError.duplicateName("同じ名前のプリセットがあります。")
        }
        let saved = ConversionPreset(name: name, options: options.normalized(), isBuiltIn: false)
        var next = customPresets
        if let index = existingIndex {
            next[index] = saved
        } else {
            next.append(saved)
        }
        try persist(next)
        customPresets = next
        return saved
    }

    public func delete(name: String) throws {
        if Self.builtIns.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            throw PresetError.builtInProtected("標準プリセットは削除できません。")
        }
        let next = customPresets.filter { $0.name.caseInsensitiveCompare(name) != .orderedSame }
        guard next.count != customPresets.count else { return }
        try persist(next)
        customPresets = next
    }

    private func validateName(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= Self.maxNameLength,
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw PresetError.invalidName("名前は1〜\(Self.maxNameLength)文字で入力してください（改行は使えません）。")
        }
        return trimmed
    }

    private func persist(_ presets: [ConversionPreset]) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(presets)
        let tempURL = dir.appendingPathComponent(".\(fileURL.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: tempURL, options: .atomic)
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tempURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var conversion: ConversionPresetOptions = ConversionPresetOptions()
    public var metadataAuthor: String = ""
    public var folderSortIndex: Int = 0
    public var gridView: Bool = false
    public var lastOutputDirectory: String = ""
    public var inspectorVisible: Bool = true
    public var windowWidth: Double = 1240
    public var windowHeight: Double = 820

    public init() {}

    public static var fileURL: URL {
        AppConfig.dataDirectory.appendingPathComponent("settings.json")
    }

    public static func load() -> AppSettings {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AppSettings()
        }
        do {
            let data = try Data(contentsOf: url)
            var loaded = try JSONDecoder().decode(AppSettings.self, from: data)
            loaded.sanitize()
            return loaded
        } catch {
            AppLogger.shared.warning("設定を読み込めませんでした（既定値を使います）: \(error.localizedDescription)")
            return AppSettings()
        }
    }

    public mutating func save() {
        sanitize()
        let url = Self.fileURL
        let dir = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: url, options: .atomic)
        } catch {
            AppLogger.shared.warning("設定を保存できませんでした: \(error.localizedDescription)")
        }
    }

    public mutating func sanitize() {
        conversion = conversion.normalized()
        if !(0...2).contains(folderSortIndex) { folderSortIndex = 0 }
        if !windowWidth.isFinite || windowWidth < 800 || windowWidth > 10000 { windowWidth = 1240 }
        if !windowHeight.isFinite || windowHeight < 600 || windowHeight > 10000 { windowHeight = 820 }
    }
}
