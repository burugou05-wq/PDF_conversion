import Foundation

public struct UpdateReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: String
    public let notes: String
    public let publishedAt: Date?
    public let releasePageURL: URL
    public let dmgAssetName: String
    public let dmgDownloadURL: URL
    public let dmgSizeBytes: Int64
}

public struct UpdateCheckResult: Equatable, Sendable {
    public let release: UpdateReleaseInfo?
    public let checkedAt: Date?
    public let errorMessage: String?

    public var succeeded: Bool { errorMessage == nil }
}

public enum UpdateService {
    public static let apiURL = URL(string: "https://api.github.com/repos/\(AppConfig.repository)/releases/latest")!
    public static let releasesPageURL = URL(string: "https://github.com/\(AppConfig.repository)/releases")!
    public static let disableEnvKey = "IMAGETOPDF_DISABLE_UPDATE_CHECK"
    private static let releaseDownloadPrefix = "/\(AppConfig.repository)/releases/download/"
    private static let releasePagePrefix = "/\(AppConfig.repository)/releases"
    private static let cacheInterval: TimeInterval = 6 * 3600

    private struct CachePayload: Codable {
        let fetchedAt: Date
        let body: Data
    }

    private static var cacheURL: URL {
        AppConfig.dataDirectory.appendingPathComponent("update-cache.json")
    }

    public static var automaticCheckDisabled: Bool {
        guard let value = ProcessInfo.processInfo.environment[disableEnvKey] else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func checkLatest(forceRefresh: Bool) async -> UpdateCheckResult {
        let cached = readCache()
        var checkedAt = cached?.fetchedAt
        var data: Data?

        if !forceRefresh, let cached, Date().timeIntervalSince(cached.fetchedAt) < cacheInterval {
            data = cached.body
        }

        if data == nil {
            var request = URLRequest(url: apiURL, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("ImageToPDF-Mac/\(AppConfig.version)", forHTTPHeaderField: "User-Agent")
            do {
                let (fetched, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    return UpdateCheckResult(
                        release: nil,
                        checkedAt: checkedAt,
                        errorMessage: "GitHub API が HTTP \(http.statusCode) を返しました"
                    )
                }
                data = fetched
                checkedAt = Date()
                writeCache(CachePayload(fetchedAt: checkedAt!, body: fetched))
            } catch {
                return UpdateCheckResult(
                    release: nil,
                    checkedAt: checkedAt,
                    errorMessage: error.localizedDescription
                )
            }
        }

        guard let payload = data else {
            return UpdateCheckResult(release: nil, checkedAt: checkedAt, errorMessage: "リリース情報を取得できませんでした")
        }

        do {
            let parsed = try parseLatestRelease(data: payload, currentVersion: AppConfig.version)
            return UpdateCheckResult(release: parsed, checkedAt: checkedAt, errorMessage: nil)
        } catch {
            return UpdateCheckResult(release: nil, checkedAt: checkedAt, errorMessage: error.localizedDescription)
        }
    }

    /// Parses GitHub Releases JSON and returns an update ONLY if a newer release
    /// explicitly includes a valid macOS `.dmg` asset (never `.exe`).
    public static func parseLatestRelease(data: Data, currentVersion: String) throws -> UpdateReleaseInfo? {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ConversionValidationError("リリース情報の形式が不正です")
        }
        if (json["draft"] as? Bool) == true || (json["prerelease"] as? Bool) == true {
            return nil
        }
        guard let tagName = json["tag_name"] as? String, isSafeTagName(tagName) else {
            return nil
        }

        let remoteVersion = String(tagName.dropFirst())
        guard isVersion(remoteVersion, newerThan: currentVersion) else {
            return nil
        }

        guard let assets = json["assets"] as? [[String: Any]],
              let dmgAsset = selectMacDmgAsset(from: assets, tagName: tagName) else {
            // Releases without a macOS .dmg (e.g., Windows-only .exe releases) must not trigger Mac updates.
            return nil
        }

        let htmlUrlString = json["html_url"] as? String
        let pageURL = isTrustedReleasePageURL(htmlUrlString)
            ? URL(string: htmlUrlString!)!
            : releasesPageURL
        let body = (json["body"] as? String) ?? ""
        let publishedString = json["published_at"] as? String
        let publishedAt = publishedString.flatMap { ISO8601DateFormatter().date(from: $0) }

        return UpdateReleaseInfo(
            tagName: tagName,
            version: remoteVersion,
            notes: body,
            publishedAt: publishedAt,
            releasePageURL: pageURL,
            dmgAssetName: dmgAsset.name,
            dmgDownloadURL: dmgAsset.url,
            dmgSizeBytes: dmgAsset.size
        )
    }

    private static func selectMacDmgAsset(
        from assets: [[String: Any]],
        tagName: String
    ) -> (name: String, url: URL, size: Int64)? {
        var candidates: [(name: String, url: URL, size: Int64)] = []
        for asset in assets {
            guard let name = asset["name"] as? String,
                  let urlString = asset["browser_download_url"] as? String,
                  isMacDmgAssetName(name),
                  isTrustedAssetURL(urlString, tagName: tagName, assetName: name),
                  let url = URL(string: urlString) else {
                continue
            }
            let size = (asset["size"] as? NSNumber)?.int64Value ?? 0
            candidates.append((name: name, url: url, size: size))
        }
        if let archExact = candidates.first(where: { $0.name.localizedCaseInsensitiveContains("x86_64") }) {
            return archExact
        }
        if let universal = candidates.first(where: { $0.name.localizedCaseInsensitiveContains("universal") }) {
            return universal
        }
        return candidates.first
    }

    public static func isMacDmgAssetName(_ name: String) -> Bool {
        guard isSafeAssetName(name) else { return false }
        let lower = name.lowercased()
        guard lower.hasSuffix(".dmg"), !lower.hasSuffix(".exe") else { return false }
        return name.hasPrefix("ImageToPDF-") && lower.contains("macos")
    }

    public static func isSafeTagName(_ tagName: String) -> Bool {
        guard tagName.count <= 32, tagName.first == "v" else { return false }
        let parts = tagName.dropFirst().split(separator: ".", omittingEmptySubsequences: false)
        guard (2...4).contains(parts.count) else { return false }
        return parts.allSatisfy { !$0.isEmpty && $0.unicodeScalars.allSatisfy { (48...57).contains($0.value) } }
    }

    public static func isSafeAssetName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 128, name != ".", name != ".." else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (48...57).contains(v) || (65...90).contains(v) || (97...122).contains(v) || v == 46 || v == 45 || v == 95
        }
    }

    public static func isTrustedAssetURL(_ urlString: String?, tagName: String, assetName: String) -> Bool {
        guard let urlString,
              let components = URLComponents(string: urlString),
              components.scheme == "https",
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              let host = components.host?.lowercased(),
              host == "github.com" else {
            return false
        }
        let expected = releaseDownloadPrefix + tagName + "/" + assetName
        return components.path.caseInsensitiveCompare(expected) == .orderedSame
    }

    public static func isTrustedReleasePageURL(_ urlString: String?) -> Bool {
        guard let urlString,
              let components = URLComponents(string: urlString),
              components.scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host?.lowercased(),
              host == "github.com" else {
            return false
        }
        let path = components.path
        return path == releasePagePrefix || path.hasPrefix(releasePagePrefix + "/")
    }

    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = candidate.split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for index in 0..<count {
            let va = index < a.count ? a[index] : 0
            let vb = index < b.count ? b[index] : 0
            if va != vb { return va > vb }
        }
        return false
    }

    public static func downloadMacDmg(release: UpdateReleaseInfo) async throws -> URL {
        guard isMacDmgAssetName(release.dmgAssetName),
              isTrustedAssetURL(release.dmgDownloadURL.absoluteString, tagName: release.tagName, assetName: release.dmgAssetName) else {
            throw ConversionValidationError("macOS 用 DMG の URL が信頼できないため中止しました")
        }

        let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let destination = uniqueDownloadURL(in: downloadsDir, fileName: release.dmgAssetName)

        let session = URLSession(configuration: .ephemeral, delegate: TrustedRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: release.dmgDownloadURL, timeoutInterval: 60)
        request.setValue("ImageToPDF-Mac/\(AppConfig.version)", forHTTPHeaderField: "User-Agent")

        let (tempURL, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ConversionValidationError("DMG のダウンロードに失敗しました")
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    private static func uniqueDownloadURL(in dir: URL, fileName: String) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = dir.appendingPathComponent(fileName)
        var suffix = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base) (\(suffix)).\(ext)")
            suffix += 1
        }
        return candidate
    }

    private static func readCache() -> CachePayload? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(CachePayload.self, from: data)
    }

    private static func writeCache(_ payload: CachePayload) {
        let dir = AppConfig.dataDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let encoded = try? encoder.encode(payload) {
            try? encoded.write(to: cacheURL, options: .atomic)
        }
    }
}

private final class TrustedRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url,
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "github.com"
                || host.hasSuffix(".github.com")
                || host == "githubusercontent.com"
                || host.hasSuffix(".githubusercontent.com") else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
