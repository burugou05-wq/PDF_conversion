import Foundation

public struct FileEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let parentDirectory: String
    public let fileSizeBytes: Int64?
    public let isPdf: Bool

    public init(url: URL) {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        self.id = resolved.path
        self.url = resolved
        self.name = resolved.lastPathComponent
        self.parentDirectory = resolved.deletingLastPathComponent().path
        self.isPdf = resolved.pathExtension.lowercased() == "pdf"
        if let attrs = try? FileManager.default.attributesOfItem(atPath: resolved.path),
           let size = attrs[.size] as? NSNumber {
            self.fileSizeBytes = size.int64Value
        } else {
            self.fileSizeBytes = nil
        }
    }

    public var formattedSize: String {
        guard let length = fileSizeBytes else { return "" }
        if length < 1024 {
            return "\(length) B"
        }
        if length < 1024 * 1024 {
            return String(format: "%.1f KB", Double(length) / 1024.0)
                .replacingOccurrences(of: ".0 KB", with: " KB")
        }
        return String(format: "%.1f MB", Double(length) / (1024.0 * 1024.0))
            .replacingOccurrences(of: ".0 MB", with: " MB")
    }
}

public enum NaturalSorting {
    private enum Token: Comparable {
        case text(String)
        case number(digits: [UInt8], raw: String)

        static func < (lhs: Token, rhs: Token) -> Bool {
            switch (lhs, rhs) {
            case let (.text(a), .text(b)):
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            case (.text, .number):
                // Match natural_key tuple ordering where (0, str) < (1, int).
                return true
            case (.number, .text):
                return false
            case let (.number(aDigits, _), .number(bDigits, _)):
                return compareDigitSlices(aDigits, bDigits) == .orderedAscending
            }
        }
    }

    /// Compare two ASCII digit runs numerically without integer overflow.
    private static func compareDigitSlices(_ lhs: [UInt8], _ rhs: [UInt8]) -> ComparisonResult {
        let a = lhs.drop(while: { $0 == 48 })
        let b = rhs.drop(while: { $0 == 48 })
        if a.count != b.count {
            return a.count < b.count ? .orderedAscending : .orderedDescending
        }
        for (x, y) in zip(a, b) where x != y {
            return x < y ? .orderedAscending : .orderedDescending
        }
        return .orderedSame
    }

    private static func tokenize(_ name: String) -> [Token] {
        var tokens: [Token] = []
        var textBuffer = ""
        var digitBuffer: [UInt8] = []
        var rawDigits = ""

        func flushText() {
            if !textBuffer.isEmpty {
                tokens.append(.text(textBuffer))
                textBuffer.removeAll(keepingCapacity: true)
            }
        }

        func flushDigits() {
            if !digitBuffer.isEmpty {
                tokens.append(.number(digits: digitBuffer, raw: rawDigits))
                digitBuffer.removeAll(keepingCapacity: true)
                rawDigits.removeAll(keepingCapacity: true)
            }
        }

        // Only ASCII '0'...'9' are treated as numeric runs so Unicode lookalikes like "²" never crash or mis-sort.
        for scalar in name.unicodeScalars {
            if scalar.value >= 48 && scalar.value <= 57 {
                flushText()
                digitBuffer.append(UInt8(scalar.value))
                rawDigits.unicodeScalars.append(scalar)
            } else {
                flushDigits()
                textBuffer.unicodeScalars.append(scalar)
            }
        }
        flushText()
        flushDigits()
        return tokens
    }

    public static func compareNames(_ lhs: String, _ rhs: String) -> Bool {
        let leftTokens = tokenize(lhs)
        let rightTokens = tokenize(rhs)
        for (a, b) in zip(leftTokens, rightTokens) {
            if a < b { return true }
            if b < a { return false }
        }
        if leftTokens.count != rightTokens.count {
            return leftTokens.count < rightTokens.count
        }
        return lhs < rhs
    }
}

public enum FileDiscovery {
    public static func isSupportedFile(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return false
        }
        return AppConfig.supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func listSupportedFiles(in folderURL: URL, sortMode: FolderSortMode) -> [URL] {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let files = children.filter { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { return false }
            return AppConfig.supportedExtensions.contains(url.pathExtension.lowercased())
        }
        return sortURLs(files, mode: sortMode)
    }

    public static func sortURLs(_ urls: [URL], mode: FolderSortMode) -> [URL] {
        switch mode {
        case .number:
            return urls.sorted {
                NaturalSorting.compareNames($0.lastPathComponent, $1.lastPathComponent)
            }
        case .date:
            return urls.sorted { lhs, rhs in
                let leftDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rightDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if leftDate != rightDate {
                    return leftDate > rightDate
                }
                return lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
            }
        case .name:
            return urls.sorted { lhs, rhs in
                let cmp = lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                return lhs.lastPathComponent < rhs.lastPathComponent
            }
        }
    }
}

public final class FileCollection {
    public private(set) var items: [FileEntry] = []
    public private(set) var lastDuplicateCount: Int = 0
    public var searchQuery: String = ""

    public init() {}

    public var isFiltered: Bool { !searchQuery.isEmpty }

    public var visibleItems: [FileEntry] {
        guard !searchQuery.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(searchQuery) }
    }

    @discardableResult
    public func add(urls: [URL], sortMode: FolderSortMode) -> Int {
        var known = Set(items.map(\.id))
        var added = 0
        lastDuplicateCount = 0
        var pendingFiles: [URL] = []

        func flushPending() {
            guard !pendingFiles.isEmpty else { return }
            for url in FileDiscovery.sortURLs(pendingFiles, mode: sortMode) {
                if appendIfNew(url, known: &known) {
                    added += 1
                }
            }
            pendingFiles.removeAll(keepingCapacity: true)
        }

        for url in urls {
            let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir) else {
                continue
            }
            if isDir.boolValue {
                flushPending()
                for child in FileDiscovery.listSupportedFiles(in: resolved, sortMode: sortMode) {
                    if appendIfNew(child, known: &known) {
                        added += 1
                    }
                }
            } else if AppConfig.supportedExtensions.contains(resolved.pathExtension.lowercased()) {
                pendingFiles.append(resolved)
            }
        }
        flushPending()
        return added
    }

    private func appendIfNew(_ url: URL, known: inout Set<String>) -> Bool {
        let entry = FileEntry(url: url)
        guard known.insert(entry.id).inserted else {
            lastDuplicateCount += 1
            return false
        }
        items.append(entry)
        return true
    }

    public func remove(ids: Set<String>) {
        items.removeAll { ids.contains($0.id) }
    }

    public func removeRelative(to anchorID: String, above: Bool) {
        guard let index = items.firstIndex(where: { $0.id == anchorID }) else { return }
        if above {
            items.removeFirst(index)
        } else if index + 1 < items.count {
            items.removeLast(items.count - index - 1)
        }
    }

    public func clear() {
        items.removeAll()
    }

    public func move(ids: Set<String>, direction: Int) {
        guard !ids.isEmpty else { return }
        if direction < 0 {
            for index in 1..<items.count {
                if ids.contains(items[index].id) && !ids.contains(items[index - 1].id) {
                    items.swapAt(index - 1, index)
                }
            }
        } else {
            for index in stride(from: items.count - 2, through: 0, by: -1) {
                if ids.contains(items[index].id) && !ids.contains(items[index + 1].id) {
                    items.swapAt(index, index + 1)
                }
            }
        }
    }

    public func moveToBoundary(ids: Set<String>, toTop: Bool) {
        guard !ids.isEmpty else { return }
        let moving = items.filter { ids.contains($0.id) }
        let remaining = items.filter { !ids.contains($0.id) }
        items = toTop ? moving + remaining : remaining + moving
    }

    public func move(ids: Set<String>, toTargetIndex targetIndex: Int) {
        guard !ids.isEmpty else { return }
        let moving = items.filter { ids.contains($0.id) }
        var remaining = items.filter { !ids.contains($0.id) }
        let clamped = max(0, min(targetIndex, remaining.count))
        remaining.insert(contentsOf: moving, at: clamped)
        items = remaining
    }

    public func moveFromVisibleOffsets(source: IndexSet, destination: Int) {
        guard !isFiltered else { return }
        var updated = items
        let moving = source.map { updated[$0] }
        let movingIDs = Set(moving.map(\.id))
        let adjustedDestination = destination - source.count(where: { $0 < destination })
        updated.removeAll { movingIDs.contains($0.id) }
        let clamped = max(0, min(adjustedDestination, updated.count))
        updated.insert(contentsOf: moving, at: clamped)
        items = updated
    }
}
