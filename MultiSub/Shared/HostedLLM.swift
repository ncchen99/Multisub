//
//  HostedLLM.swift
//  MultiSub
//
//  Built-in Free Hosted AI client backed by the MultiSub Cloudflare Worker.
//  Shared between the host app and the Safari extension.
//
//  Identifies this Mac with a hardware-bound SHA-256 fingerprint derived from
//  IOPlatformUUID (with an App-Group fallback only if IOKit is unavailable),
//  caches the signed bearer token, latest daily quota snapshot, and cumulative
//  usage statistics in `hosted-state.json` inside the shared App Group folder.
//

import CryptoKit
import Foundation
import IOKit

// MARK: - Data Models

struct HostedQuota: Codable, Equatable, Sendable {
    var scope: String
    var day: String
    var limit: Int
    var used: Int
    var remaining: Int
    var episodeCost: Int
    var movieCost: Int
    var episodesLeft: Int
    var moviesLeft: Int
    var resetAt: String
    var limitedBy: String

    init(
        scope: String = "daily",
        day: String = "",
        limit: Int = 6,
        used: Int = 0,
        remaining: Int = 6,
        episodeCost: Int = 1,
        movieCost: Int = 2,
        episodesLeft: Int = 6,
        moviesLeft: Int = 3,
        resetAt: String = "",
        limitedBy: String = "device"
    ) {
        self.scope = scope
        self.day = day
        self.limit = limit
        self.used = used
        self.remaining = remaining
        self.episodeCost = episodeCost
        self.movieCost = movieCost
        self.episodesLeft = episodesLeft
        self.moviesLeft = moviesLeft
        self.resetAt = resetAt
        self.limitedBy = limitedBy
    }

    enum CodingKeys: String, CodingKey {
        case scope, day, limit, used, remaining, episodeCost, movieCost, episodesLeft, moviesLeft, resetAt, limitedBy
    }

    init(from decoder: Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scope = (try? c.decodeIfPresent(String.self, forKey: .scope)) ?? "daily"
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? ""
        limit = (try? c.decodeIfPresent(Int.self, forKey: .limit)) ?? 6
        used = (try? c.decodeIfPresent(Int.self, forKey: .used)) ?? 0
        remaining = (try? c.decodeIfPresent(Int.self, forKey: .remaining)) ?? max(0, limit - used)
        episodeCost = (try? c.decodeIfPresent(Int.self, forKey: .episodeCost)) ?? 1
        movieCost = (try? c.decodeIfPresent(Int.self, forKey: .movieCost)) ?? 2
        episodesLeft = (try? c.decodeIfPresent(Int.self, forKey: .episodesLeft)) ?? (episodeCost > 0 ? remaining / episodeCost : 0)
        moviesLeft = (try? c.decodeIfPresent(Int.self, forKey: .moviesLeft)) ?? (movieCost > 0 ? remaining / movieCost : 0)
        resetAt = (try? c.decodeIfPresent(String.self, forKey: .resetAt)) ?? ""
        limitedBy = (try? c.decodeIfPresent(String.self, forKey: .limitedBy)) ?? "device"
    }

    /// Plist-compatible dictionary for native messaging replies.
    var dictionary: [String: Any] {
        [
            "scope": scope,
            "day": day,
            "limit": limit,
            "used": used,
            "remaining": remaining,
            "episodeCost": episodeCost,
            "movieCost": movieCost,
            "episodesLeft": episodesLeft,
            "moviesLeft": moviesLeft,
            "resetAt": resetAt,
            "limitedBy": limitedBy,
        ]
    }
}

struct HostedUsageStats: Codable, Equatable, Sendable {
    /// Milliseconds since epoch when the hosted AI was first used (0 if never).
    var firstUsedAt: Double = 0
    var totalLines: Int = 0
    var totalRequests: Int = 0
    var totalInputTokens: Int = 0
    var totalOutputTokens: Int = 0
    var totalCostUsd: Double = 0
    var seenMovieIds: [String] = []

    init() {}

    enum CodingKeys: String, CodingKey {
        case firstUsedAt, totalLines, totalRequests, totalInputTokens, totalOutputTokens, totalCostUsd, seenMovieIds
    }

    init(from decoder: Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstUsedAt = (try? c.decodeIfPresent(Double.self, forKey: .firstUsedAt)) ?? 0
        totalLines = (try? c.decodeIfPresent(Int.self, forKey: .totalLines)) ?? 0
        totalRequests = (try? c.decodeIfPresent(Int.self, forKey: .totalRequests)) ?? 0
        totalInputTokens = (try? c.decodeIfPresent(Int.self, forKey: .totalInputTokens)) ?? 0
        totalOutputTokens = (try? c.decodeIfPresent(Int.self, forKey: .totalOutputTokens)) ?? 0
        totalCostUsd = (try? c.decodeIfPresent(Double.self, forKey: .totalCostUsd)) ?? 0
        seenMovieIds = (try? c.decodeIfPresent([String].self, forKey: .seenMovieIds)) ?? []
    }

    var dictionary: [String: Any] {
        [
            "firstUsedAt": firstUsedAt,
            "totalLines": totalLines,
            "totalRequests": totalRequests,
            "totalInputTokens": totalInputTokens,
            "totalOutputTokens": totalOutputTokens,
            "totalCostUsd": totalCostUsd,
            "seenMovieIds": seenMovieIds,
        ]
    }
}

struct HostedState: Codable, Equatable, Sendable {
    var deviceHash: String
    var token: String?
    var lastQuota: HostedQuota?
    var usage: HostedUsageStats

    init(
        deviceHash: String,
        token: String? = nil,
        lastQuota: HostedQuota? = nil,
        usage: HostedUsageStats = HostedUsageStats()
    ) {
        self.deviceHash = deviceHash
        self.token = token
        self.lastQuota = lastQuota
        self.usage = usage
    }

    enum CodingKeys: String, CodingKey {
        case deviceHash, token, lastQuota, usage
    }

    init(from decoder: Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceHash = (try? c.decodeIfPresent(String.self, forKey: .deviceHash)) ?? ""
        token = try? c.decodeIfPresent(String.self, forKey: .token)
        lastQuota = try? c.decodeIfPresent(HostedQuota.self, forKey: .lastQuota)
        usage = (try? c.decodeIfPresent(HostedUsageStats.self, forKey: .usage)) ?? HostedUsageStats()
    }
}

struct HostedTestResult: Sendable, Equatable {
    let latencyMs: Int
    let sample: String
    let model: String
    let quota: HostedQuota?
}

// MARK: - Errors

enum HostedLLMError: Error, LocalizedError, Sendable, Equatable {
    case quotaExceeded(detail: String, quota: HostedQuota?)
    case rateLimited(String)
    case authFailed(String)
    case network(String)
    case badResponse(String)
    case provider(Int, String)

    /// Stable error code shared with the extension JS and SwiftUI views.
    var code: String {
        switch self {
        case .quotaExceeded: return "quota-exceeded"
        case .rateLimited: return "rate-limited"
        case .authFailed: return "auth-failed"
        case .network: return "network"
        case .badResponse, .provider: return "provider-error"
        }
    }

    var message: String {
        switch self {
        case .quotaExceeded(let detail, _):
            return detail.isEmpty
                ? "今日免費 AI 額度已用完（每日 6 集劇集或 3 部電影），明天會自動重置，或到設定填入自己的 API Key 繼續使用。"
                : detail
        case .rateLimited(let m), .authFailed(let m), .network(let m), .badResponse(let m), .provider(_, let m):
            return m
        }
    }

    var quota: HostedQuota? {
        if case .quotaExceeded(_, let q) = self { return q }
        return nil
    }

    var errorDescription: String? { message }
}

// MARK: - Client Actor

actor HostedLLM {
    static let shared = HostedLLM()

    static let baseURLString = "https://multisub-api.ncchen99.workers.dev"
    static let requestTimeout: TimeInterval = 60

    private var registerTask: Task<String, Error>?

    // MARK: - Shared State Helpers

    nonisolated static var stateFileURL: URL {
        MultiSubPaths.sharedRoot.appendingPathComponent("hosted-state.json")
    }

    private nonisolated static var fallbackDeviceIDFileURL: URL {
        MultiSubPaths.sharedRoot.appendingPathComponent("hosted-device-id")
    }

    private nonisolated static let stateLock = NSLock()

    /// Fast synchronous read of cumulative hosted usage stats (safe from SwiftUI / appex).
    nonisolated static func readUsage() -> HostedUsageStats {
        loadState().usage
    }

    /// Fast synchronous read of the last known daily quota snapshot.
    nonisolated static func readCachedQuota() -> HostedQuota? {
        loadState().lastQuota
    }

    /// Sanitizes any raw movie ID to match `/^[A-Za-z0-9_-]{1,64}$/` with `"unknown"` fallback.
    nonisolated static func sanitizeMovieId(_ raw: String?) -> String {
        guard let raw else { return "unknown" }
        let filtered = raw.unicodeScalars.filter { scalar in
            scalar.isASCII && (
                (scalar.value >= 0x30 && scalar.value <= 0x39) || // 0-9
                (scalar.value >= 0x41 && scalar.value <= 0x5A) || // A-Z
                (scalar.value >= 0x61 && scalar.value <= 0x7A) || // a-z
                scalar == "_" || scalar == "-"
            )
        }
        let cleaned = String(String.UnicodeScalarView(filtered).prefix(64))
        return cleaned.isEmpty ? "unknown" : cleaned
    }

    /// Hardware-bound 64-char lowercase hex SHA-256 device fingerprint.
    /// Reads macOS IOPlatformUUID via IOKit so deleting the app or clearing
    /// Safari data keeps the exact same device hash. Falls back to a persisted
    /// UUID in the App Group container only if IOPlatformUUID is unreadable.
    nonisolated static func deviceHash() -> String {
        let seed: String
        if let platformUUID = readHardwarePlatformUUID() {
            seed = platformUUID
        } else {
            seed = readOrCreateFallbackDeviceID()
        }
        let digest = SHA256.hash(data: Data(("multisub-safari-v1:" + seed).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func readHardwarePlatformUUID() -> String? {
        let matching = IOServiceMatching("IOPlatformExpertDevice")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let raw = IORegistryEntryCreateCFProperty(
            service,
            kIOPlatformUUIDKey as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private nonisolated static func readOrCreateFallbackDeviceID() -> String {
        let url = fallbackDeviceIDFileURL
        if let existing = try? String(contentsOf: url, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString
        try? Data(generated.utf8).write(to: url, options: .atomic)
        return generated
    }

    nonisolated static func loadState() -> HostedState {
        let hash = deviceHash()
        let url = stateFileURL
        guard let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode(HostedState.self, from: data)
        else {
            return HostedState(deviceHash: hash)
        }
        if decoded.deviceHash != hash {
            // Hardware hash changed or file had empty hash; keep usage, drop stale token.
            decoded.deviceHash = hash
            decoded.token = nil
        }
        return decoded
    }

    @discardableResult
    private nonisolated static func updateState(_ mutate: (inout HostedState) -> Void) -> HostedState {
        let url = stateFileURL
        var result = HostedState(deviceHash: deviceHash())
        coordinatedWrite(at: url) { writeURL in
            var state = loadState(from: writeURL)
            mutate(&state)
            if let data = try? JSONEncoder().encode(state) {
                try? data.write(to: writeURL, options: .atomic)
            }
            result = state
        }
        return result
    }

    private nonisolated static func loadState(from url: URL) -> HostedState {
        let hash = deviceHash()
        guard let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode(HostedState.self, from: data)
        else {
            return HostedState(deviceHash: hash)
        }
        if decoded.deviceHash != hash {
            decoded.deviceHash = hash
            decoded.token = nil
        }
        return decoded
    }

    private nonisolated static func coordinatedWrite(at url: URL, _ body: (URL) -> Void) {
        stateLock.lock()
        defer { stateLock.unlock() }
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: .forMerging, error: &coordinationError
        ) { writeURL in
            body(writeURL)
        }
        if coordinationError != nil { body(url) }
    }

    private nonisolated static var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.3.0"
    }

    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = requestTimeout
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    // MARK: - Public API

    func fetchQuota(timeout: TimeInterval? = nil) async throws -> HostedQuota {
        let data = try await authedRequest(path: "/v1/quota", method: "GET", body: nil, timeout: timeout)
        let decoded = try decode(QuotaResponse.self, from: data)
        Self.updateState { $0.lastQuota = decoded.quota }
        return decoded.quota
    }

    func testEngine(targetLang: String = "zh-TW") async throws -> HostedTestResult {
        let payload = TestRequest(targetLang: targetLang)
        let body = try JSONEncoder().encode(payload)
        let data = try await authedRequest(path: "/v1/test", method: "POST", body: body)
        let decoded = try decode(TestResponse.self, from: data)
        if let quota = decoded.quota {
            Self.updateState { $0.lastQuota = quota }
        }
        return HostedTestResult(
            latencyMs: decoded.latencyMs,
            sample: decoded.sample,
            model: decoded.model ?? "",
            quota: decoded.quota
        )
    }

    func translateLines(
        movieId: String,
        totalCues: Int?,
        isMovie: Bool?,
        lines: [String],
        targetLang: String,
        reference: [String?]?,
        glossary: [String: String]?
    ) async throws -> [String] {
        guard !lines.isEmpty else { return [] }
        let safeMovieId = Self.sanitizeMovieId(movieId)
        let payload = TranslateRequest(
            movieId: safeMovieId,
            totalCues: totalCues,
            isMovie: isMovie,
            lines: lines,
            targetLang: targetLang,
            reference: reference,
            glossary: glossary
        )
        let body = try JSONEncoder().encode(payload)
        let data = try await authedRequest(path: "/v1/translate", method: "POST", body: body)
        let decoded = try decode(TranslateResponse.self, from: data)
        recordMeteredCall(movieId: safeMovieId, lineCount: lines.count, usage: decoded.usage, quota: decoded.quota)
        return decoded.translations
    }

    func extractGlossary(
        movieId: String,
        totalCues: Int?,
        isMovie: Bool?,
        pairs: [(source: String, reference: String)],
        targetLang: String
    ) async throws -> [String: String] {
        guard !pairs.isEmpty else { return [:] }
        let safeMovieId = Self.sanitizeMovieId(movieId)
        let payload = GlossaryRequest(
            movieId: safeMovieId,
            totalCues: totalCues,
            isMovie: isMovie,
            pairs: pairs.map { GlossaryPair(source: $0.source, reference: $0.reference) },
            targetLang: targetLang
        )
        let body = try JSONEncoder().encode(payload)
        let data = try await authedRequest(path: "/v1/extract-glossary", method: "POST", body: body)
        let decoded = try decode(GlossaryResponse.self, from: data)
        recordMeteredCall(movieId: safeMovieId, lineCount: pairs.count, usage: decoded.usage, quota: decoded.quota)
        return decoded.glossary
    }

    func annotateLines(
        movieId: String,
        totalCues: Int?,
        isMovie: Bool?,
        lines: [String],
        context: [String],
        reference: [String?]?,
        candidates: [[String]]?,
        sourceLang: String,
        targetLang: String,
        level: String
    ) async throws -> [[Annotation]] {
        guard !lines.isEmpty else { return [] }
        let safeMovieId = Self.sanitizeMovieId(movieId)
        let payload = AnnotateRequest(
            movieId: safeMovieId,
            totalCues: totalCues,
            isMovie: isMovie,
            lines: lines,
            context: context,
            reference: reference,
            candidates: candidates,
            sourceLang: sourceLang,
            targetLang: targetLang,
            level: level
        )
        let body = try JSONEncoder().encode(payload)
        let data = try await authedRequest(path: "/v1/annotate", method: "POST", body: body)
        let decoded = try decode(AnnotateResponse.self, from: data)
        recordMeteredCall(movieId: safeMovieId, lineCount: lines.count, usage: decoded.usage, quota: decoded.quota)
        return decoded.annotations
    }

    func extractVocabSegment(
        movieId: String,
        totalCues: Int?,
        isMovie: Bool?,
        lines: [String],
        targetLang: String
    ) async throws -> [RawVocabEntry] {
        guard !lines.isEmpty else { return [] }
        let safeMovieId = Self.sanitizeMovieId(movieId)
        let payload = ExtractVocabRequest(
            movieId: safeMovieId,
            totalCues: totalCues,
            isMovie: isMovie,
            lines: lines,
            targetLang: targetLang
        )
        let body = try JSONEncoder().encode(payload)
        let data = try await authedRequest(path: "/v1/extract-vocab", method: "POST", body: body)
        let decoded = try decode(ExtractVocabResponse.self, from: data)
        recordMeteredCall(movieId: safeMovieId, lineCount: lines.count, usage: decoded.usage, quota: decoded.quota)
        return decoded.entries.compactMap { entry -> RawVocabEntry? in
            let word = entry.word.trimmingCharacters(in: .whitespacesAndNewlines)
            let lemma = entry.lemma.trimmingCharacters(in: .whitespacesAndNewlines)
            let defEn = entry.definitionEn.trimmingCharacters(in: .whitespacesAndNewlines)
            let trans = entry.translation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty, !lemma.isEmpty, !defEn.isEmpty, !trans.isEmpty else { return nil }
            return RawVocabEntry(
                word: word,
                lemma: lemma,
                pos: entry.pos.trimmingCharacters(in: .whitespacesAndNewlines),
                cefr: entry.cefr.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                definitionEn: defEn,
                translation: trans,
                example: entry.example.trimmingCharacters(in: .whitespacesAndNewlines),
                exampleTranslation: entry.exampleTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    // MARK: - Auth & HTTP Transport

    private func ensureToken(forceRefresh: Bool = false, timeout: TimeInterval? = nil) async throws -> String {
        if !forceRefresh, let existing = Self.loadState().token, !existing.isEmpty {
            return existing
        }
        if let inFlight = registerTask {
            return try await inFlight.value
        }
        let task = Task<String, Error> {
            let hash = Self.deviceHash()
            let payload = RegisterRequest(deviceHash: hash, platform: "safari", version: Self.appVersion)
            let body = try JSONEncoder().encode(payload)
            let (data, response) = try await Self.sendRaw(
                path: "/v1/register",
                method: "POST",
                token: nil,
                body: body,
                timeout: timeout
            )
            if !(200..<300).contains(response.statusCode) {
                throw Self.classifyError(status: response.statusCode, data: data)
            }
            let decoded = try Self.decodeResponse(RegisterResponse.self, from: data)
            guard decoded.ok, !decoded.token.isEmpty else {
                throw HostedLLMError.authFailed("無法註冊 MultiSub 免費 AI 服務。")
            }
            Self.updateState { state in
                state.deviceHash = hash
                state.token = decoded.token
                if let quota = decoded.quota { state.lastQuota = quota }
            }
            return decoded.token
        }
        registerTask = task
        defer { registerTask = nil }
        return try await task.value
    }

    private func authedRequest(
        path: String,
        method: String,
        body: Data?,
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        var token = try await ensureToken(forceRefresh: false, timeout: timeout)
        for attempt in 0..<2 {
            let (data, response) = try await Self.sendRaw(
                path: path,
                method: method,
                token: token,
                body: body,
                timeout: timeout
            )
            if (200..<300).contains(response.statusCode) {
                return data
            }
            if response.statusCode == 401 && attempt == 0 {
                Self.updateState { $0.token = nil }
                token = try await ensureToken(forceRefresh: true, timeout: timeout)
                continue
            }
            throw Self.classifyError(status: response.statusCode, data: data)
        }
        throw HostedLLMError.authFailed("免費 AI 驗證失敗，請稍後再試。")
    }

    private nonisolated static func sendRaw(
        path: String,
        method: String,
        token: String?,
        body: Data?,
        timeout: TimeInterval?
    ) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: baseURLString + path) else {
            throw HostedLLMError.network("免費 AI 服務網址無效。")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout ?? requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw HostedLLMError.badResponse("免費 AI 服務回傳格式不正確。")
            }
            return (data, http)
        } catch let error as HostedLLMError {
            throw error
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw HostedLLMError.network(networkMessage(error))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw HostedLLMError.network("網路錯誤：\(error.localizedDescription)")
        }
    }

    private nonisolated static func classifyError(status: Int, data: Data) -> HostedLLMError {
        let parsed = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
        let code = parsed?.error ?? ""
        let detail = parsed?.detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let quota = parsed?.quota {
            updateState { $0.lastQuota = quota }
        }
        if code == "quota-exceeded" || (status == 429 && parsed?.quota?.remaining == 0) {
            return .quotaExceeded(detail: detail, quota: parsed?.quota)
        }
        if code == "rate-limited" || status == 429 {
            return .rateLimited(detail.isEmpty ? "請求太頻繁，請稍後再試。" : detail)
        }
        if code == "auth-failed" || status == 401 || status == 403 {
            return .authFailed(detail.isEmpty ? "免費 AI 驗證失敗，請稍後再試。" : detail)
        }
        if !detail.isEmpty {
            return .provider(status, detail)
        }
        return .provider(status, "免費 AI 服務暫時出錯（HTTP \(status)），請稍後再試。")
    }

    private nonisolated static func networkMessage(_ error: URLError) -> String {
        switch error.code {
        case .timedOut:
            return "連線逾時，請檢查網路後再試。"
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "沒有網路連線。"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "連不上 MultiSub 免費 AI 伺服器，請檢查網路。"
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            return "無法建立安全連線。"
        default:
            return "網路錯誤（\(error.code.rawValue)）。"
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try Self.decodeResponse(type, from: data)
    }

    private nonisolated static func decodeResponse<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data), envelope.ok == false {
                throw classifyError(status: 502, data: data)
            }
            throw HostedLLMError.badResponse("免費 AI 服務回傳格式不正確。")
        }
    }

    private func recordMeteredCall(movieId: String, lineCount: Int, usage: WireUsageStats?, quota: HostedQuota?) {
        let nowMs = (Date().timeIntervalSince1970 * 1000).rounded()
        Self.updateState { state in
            if let quota {
                state.lastQuota = quota
            }
            if state.usage.firstUsedAt <= 0 {
                state.usage.firstUsedAt = nowMs
            }
            state.usage.totalLines += max(0, lineCount)
            state.usage.totalRequests += 1
            if let usage {
                state.usage.totalInputTokens += max(0, usage.inputTokens)
                state.usage.totalOutputTokens += max(0, usage.outputTokens)
                state.usage.totalCostUsd += max(0, usage.estimatedCostUsd)
            }
            if movieId != "unknown", !state.usage.seenMovieIds.contains(movieId) {
                state.usage.seenMovieIds.append(movieId)
            }
        }
    }
}

// MARK: - Wire Payloads

private struct RegisterRequest: Encodable {
    let deviceHash: String
    let platform: String
    let version: String
}

private struct RegisterResponse: Decodable {
    let ok: Bool
    let token: String
    let quota: HostedQuota?
}

private struct QuotaResponse: Decodable {
    let ok: Bool
    let quota: HostedQuota
}

private struct TestRequest: Encodable {
    let targetLang: String
}

private struct TestResponse: Decodable {
    let ok: Bool
    let latencyMs: Int
    let sample: String
    let model: String?
    let quota: HostedQuota?
}

private struct WireUsageStats: Decodable {
    let inputTokens: Int
    let outputTokens: Int
    let estimatedCostUsd: Double

    enum CodingKeys: String, CodingKey {
        case inputTokens, outputTokens, estimatedCostUsd
    }

    init(from decoder: Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = (try? c.decodeIfPresent(Int.self, forKey: .inputTokens)) ?? 0
        outputTokens = (try? c.decodeIfPresent(Int.self, forKey: .outputTokens)) ?? 0
        estimatedCostUsd = (try? c.decodeIfPresent(Double.self, forKey: .estimatedCostUsd)) ?? 0
    }
}

private struct TranslateRequest: Encodable {
    let movieId: String
    let totalCues: Int?
    let isMovie: Bool?
    let lines: [String]
    let targetLang: String
    let reference: [String?]?
    let glossary: [String: String]?
}

private struct TranslateResponse: Decodable {
    let ok: Bool
    let translations: [String]
    let model: String?
    let cached: Bool?
    let usage: WireUsageStats?
    let quota: HostedQuota?
}

private struct GlossaryPair: Encodable {
    let source: String
    let reference: String
}

private struct GlossaryRequest: Encodable {
    let movieId: String
    let totalCues: Int?
    let isMovie: Bool?
    let pairs: [GlossaryPair]
    let targetLang: String
}

private struct GlossaryResponse: Decodable {
    let ok: Bool
    let glossary: [String: String]
    let model: String?
    let cached: Bool?
    let usage: WireUsageStats?
    let quota: HostedQuota?
}

private struct AnnotateRequest: Encodable {
    let movieId: String
    let totalCues: Int?
    let isMovie: Bool?
    let lines: [String]
    let context: [String]
    let reference: [String?]?
    let candidates: [[String]]?
    let sourceLang: String
    let targetLang: String
    let level: String
}

private struct AnnotateResponse: Decodable {
    let ok: Bool
    let annotations: [[Annotation]]
    let model: String?
    let cached: Bool?
    let usage: WireUsageStats?
    let quota: HostedQuota?
}

private struct ExtractVocabRequest: Encodable {
    let movieId: String
    let totalCues: Int?
    let isMovie: Bool?
    let lines: [String]
    let targetLang: String
}

private struct WireVocabEntry: Decodable {
    let word: String
    let lemma: String
    let pos: String
    let cefr: String
    let definitionEn: String
    let translation: String
    let example: String
    let exampleTranslation: String

    enum CodingKeys: String, CodingKey {
        case word, lemma, pos, cefr, definitionEn, translation, example, exampleTranslation
    }

    init(from decoder: Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        word = (try? c.decodeIfPresent(String.self, forKey: .word)) ?? ""
        lemma = (try? c.decodeIfPresent(String.self, forKey: .lemma)) ?? ""
        pos = (try? c.decodeIfPresent(String.self, forKey: .pos)) ?? ""
        cefr = (try? c.decodeIfPresent(String.self, forKey: .cefr)) ?? ""
        definitionEn = (try? c.decodeIfPresent(String.self, forKey: .definitionEn)) ?? ""
        translation = (try? c.decodeIfPresent(String.self, forKey: .translation)) ?? ""
        example = (try? c.decodeIfPresent(String.self, forKey: .example)) ?? ""
        exampleTranslation = (try? c.decodeIfPresent(String.self, forKey: .exampleTranslation)) ?? ""
    }
}

private struct ExtractVocabResponse: Decodable {
    let ok: Bool
    let entries: [WireVocabEntry]
    let model: String?
    let cached: Bool?
    let usage: WireUsageStats?
    let quota: HostedQuota?
}

private struct ErrorEnvelope: Decodable {
    let ok: Bool?
    let error: String?
    let detail: String?
    let quota: HostedQuota?
}
