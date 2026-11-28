import Foundation

public enum AppConfig {
    public static let appName = "画像PDF変換ツール"
    public static let englishName = "Image to PDF"
    public static let version = "2.3.3.2"
    public static let bundleIdentifier = "io.github.burugou05wq.ImageToPDF"
    public static let repository = "burugou05-wq/PDF_conversion"

    public static let supportedImageExtensions: Set<String> = [
        "jpg", "jpeg", "jfif", "jpe",
        "png",
        "avif", "heic", "heif",
        "webp", "bmp", "gif",
        "tif", "tiff",
    ]

    public static let supportedExtensions: Set<String> = supportedImageExtensions.union(["pdf"])

    public static var dataDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["IMAGETOPDF_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("ImageToPDF", isDirectory: true)
    }
}

public final class AppLogger: @unchecked Sendable {
    public static let shared = AppLogger()

    private let lock = NSLock()
    private let maxFileBytes: UInt64 = 1_048_576
    private let maxRotations = 3
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    public var logFileURL: URL {
        if let override = ProcessInfo.processInfo.environment["IMAGETOPDF_APP_LOG"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return AppConfig.dataDirectory.appendingPathComponent("app.log")
    }

    public func info(_ message: String) {
        write(level: "INFO", message: message)
    }

    public func warning(_ message: String) {
        write(level: "WARN", message: message)
    }

    public func error(_ message: String, error: Error? = nil) {
        if let error {
            write(level: "ERROR", message: "\(message): \(error.localizedDescription)")
        } else {
            write(level: "ERROR", message: message)
        }
    }

    private func write(level: String, message: String) {
        lock.lock()
        defer { lock.unlock() }

        let url = logFileURL
        let dir = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            rotateIfNeeded(at: url)
            let line = "\(formatter.string(from: Date())) [\(level)] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            // Best-effort logging; never block conversion or UI.
        }
    }

    private func rotateIfNeeded(at url: URL) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? UInt64,
              size >= maxFileBytes else {
            return
        }
        let fm = FileManager.default
        let oldest = URL(fileURLWithPath: "\(url.path).\(maxRotations)")
        try? fm.removeItem(at: oldest)
        for index in stride(from: maxRotations - 1, through: 1, by: -1) {
            let src = URL(fileURLWithPath: "\(url.path).\(index)")
            let dst = URL(fileURLWithPath: "\(url.path).\(index + 1)")
            if fm.fileExists(atPath: src.path) {
                try? fm.moveItem(at: src, to: dst)
            }
        }
        try? fm.moveItem(at: url, to: URL(fileURLWithPath: "\(url.path).1"))
    }
}
