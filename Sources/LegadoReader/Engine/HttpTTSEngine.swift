import Foundation
import LegadoImport

public enum HttpTTSError: Error, LocalizedError, Equatable {
    case emptyText
    case invalidURL
    case httpStatus(Int)
    case nonAudioResponse(String)
    case emptyAudio
    case audioTooLarge
    case requestFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyText:
            return "朗读文本为空。"
        case .invalidURL:
            return "在线朗读引擎 URL 规则无效。"
        case .httpStatus(let code):
            return "在线朗读接口返回 HTTP \(code)。"
        case .nonAudioResponse(let contentType):
            return "在线朗读接口返回非音频内容（\(contentType)），该引擎可能已失效。"
        case .emptyAudio:
            return "在线朗读接口返回了空音频数据。"
        case .audioTooLarge:
            return "单段朗读音频超过 16 MiB 上限。"
        case .requestFailed(let message):
            return "在线朗读请求失败：\(message)"
        }
    }
}

public struct HttpTTSAudio {
    public let data: Data
    public let contentType: String
    public let durationMs: Int

    public init(data: Data, contentType: String, durationMs: Int) {
        self.data = data
        self.contentType = contentType
        self.durationMs = durationMs
    }
}

public enum HttpTTSEngine {
    public static let maximumAudioBytes = 16 * 1024 * 1024
    private static let fallbackBaseURL = URL(string: "https://tts.invalid")!

    public static func buildRequest(
        for engine: HttpTTSRecord,
        text: String,
        speakSpeed: Int = 10,
        cookieStorage: HTTPCookieStorage? = nil
    ) throws -> URLRequest {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { throw HttpTTSError.emptyText }
        guard HttpTTSRecord.isPlausibleURLRule(engine.url) else { throw HttpTTSError.invalidURL }

        let clampedSpeed = min(50, max(5, speakSpeed))
        var ctx = RuleContext()
        ctx.cookies = engine.enabledCookieJar ? cookieStorage : nil
        ctx.bindings["speakText"] = trimmedText
        ctx.bindings["speakSpeed"] = clampedSpeed

        var sourceFields: [String: Any] = [
            "bookSourceUrl": "httpTTS://" + engine.id,
            "bookSourceName": engine.name,
            "name": engine.name,
            "url": engine.url,
            "concurrentRate": engine.concurrentRate
        ]
        if !engine.header.isEmpty {
            sourceFields["header"] = engine.header
        }
        ctx.bindings["source"] = sourceFields

        let headers = try ScriptHeaders.map(
            source: sourceFields,
            bindings: ctx.bindings,
            variables: ctx.variables,
            library: "",
            loader: nil,
            cookies: ctx.cookies,
            interaction: nil,
            login: false
        )

        let plan = try ReaderRequest.plan(
            template: engine.url,
            base: fallbackBaseURL,
            headers: headers,
            context: ctx,
            field: "httpTTS.url"
        )
        return plan.request
    }

    public static func synthesize(
        engine: HttpTTSRecord,
        text: String,
        speakSpeed: Int = 10,
        timeout: TimeInterval = 12,
        cookieStorage: HTTPCookieStorage? = nil,
        fetch: ((URLRequest) async throws -> (Data, Int, String))? = nil
    ) async throws -> HttpTTSAudio {
        let request = try buildRequest(
            for: engine,
            text: text,
            speakSpeed: speakSpeed,
            cookieStorage: cookieStorage
        )

        let startedAt = DispatchTime.now().uptimeNanoseconds
        let rawData: Data
        let status: Int
        let rawContentType: String

        if let fetch {
            do {
                (rawData, status, rawContentType) = try await fetch(request)
            } catch let error as HttpTTSError {
                throw error
            } catch {
                throw HttpTTSError.requestFailed(error.localizedDescription)
            }
        } else {
            do {
                let page = try await SourceDownload.page(
                    request,
                    cookieStorage: engine.enabledCookieJar ? cookieStorage : nil,
                    acceptHTTPError: false,
                    allowHTTPSDowngrade: true,
                    timeout: timeout,
                    maximumBytes: maximumAudioBytes
                )
                rawData = page.data
                status = page.status
                rawContentType = page.headers["content-type"] ?? engine.contentType
            } catch let error as SourceDownloadError {
                switch error {
                case .status(let code): throw HttpTTSError.httpStatus(code)
                case .tooLarge: throw HttpTTSError.audioTooLarge
                case .invalidResponse: throw HttpTTSError.requestFailed(error.localizedDescription)
                }
            } catch let error as HttpTTSError {
                throw error
            } catch {
                throw HttpTTSError.requestFailed(error.localizedDescription)
            }
        }

        guard (200...299).contains(status) else {
            throw HttpTTSError.httpStatus(status)
        }
        guard !rawData.isEmpty else {
            throw HttpTTSError.emptyAudio
        }
        guard rawData.count <= maximumAudioBytes else {
            throw HttpTTSError.audioTooLarge
        }

        let normalizedCT = normalizeContentType(rawContentType)
        if isExplicitNonAudioContentType(normalizedCT) {
            throw HttpTTSError.nonAudioResponse(normalizedCT)
        }
        if (normalizedCT.isEmpty || normalizedCT == "application/octet-stream"),
           looksLikeTextPayload(rawData) {
            throw HttpTTSError.nonAudioResponse(normalizedCT.isEmpty ? "文本/JSON" : normalizedCT)
        }

        let elapsedNs = DispatchTime.now().uptimeNanoseconds
        let durationMs = max(1, Int((elapsedNs >= startedAt ? elapsedNs - startedAt : 0) / 1_000_000))
        let resolvedCT = normalizedCT.isEmpty ? normalizeContentType(engine.contentType) : normalizedCT
        return HttpTTSAudio(data: rawData, contentType: resolvedCT, durationMs: durationMs)
    }

    public static func splitParagraphs(_ text: String, maxLength: Int = 260) -> [String] {
        let limit = max(20, maxLength)
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var result: [String] = []
        let sentenceStops = Set<Character>(["。", "！", "？", "；", ".", "!", "?", ";", "…"])

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.count <= limit {
                result.append(trimmed)
                continue
            }

            var start = trimmed.startIndex
            while start < trimmed.endIndex {
                let remaining = trimmed.distance(from: start, to: trimmed.endIndex)
                if remaining <= limit {
                    let chunk = String(trimmed[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !chunk.isEmpty { result.append(chunk) }
                    break
                }
                let hardEnd = trimmed.index(start, offsetBy: limit)
                var splitAt = hardEnd
                var cursor = trimmed.index(before: hardEnd)
                let minSplitDistance = max(1, limit / 3)
                while cursor > start {
                    let ch = trimmed[cursor]
                    if sentenceStops.contains(ch), trimmed.distance(from: start, to: cursor) >= minSplitDistance {
                        splitAt = trimmed.index(after: cursor)
                        break
                    }
                    cursor = trimmed.index(before: cursor)
                }
                let chunk = String(trimmed[start..<splitAt]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !chunk.isEmpty { result.append(chunk) }
                start = splitAt
            }
        }
        return result
    }

    private static func normalizeContentType(_ raw: String) -> String {
        let base = raw.split(separator: ";", maxSplits: 1).first.map(String.init) ?? raw
        return base.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func isExplicitNonAudioContentType(_ ct: String) -> Bool {
        guard !ct.isEmpty else { return false }
        if ct.hasPrefix("text/") { return true }
        return [
            "application/json",
            "application/xml",
            "application/javascript",
            "application/x-javascript",
            "application/xhtml+xml"
        ].contains(ct)
    }

    private static func looksLikeTextPayload(_ data: Data) -> Bool {
        let prefix = String(decoding: data.prefix(256), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !prefix.isEmpty else { return false }
        if prefix.hasPrefix("{") || prefix.hasPrefix("[") { return true }
        if prefix.hasPrefix("<!doctype") || prefix.hasPrefix("<html") || prefix.hasPrefix("<?xml") {
            return true
        }
        return false
    }
}
