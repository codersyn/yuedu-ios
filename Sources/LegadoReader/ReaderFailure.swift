import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Classifies observed failures, never infers that an entire source is invalid.
public enum ReaderFailure: String {
    case engine = "引擎兼容或执行边界"
    case response = "网站响应异常，原因待确认"
    case network = "网络连接失败"
    case uncertain = "解析失败，原因待确认"
    case interaction = "人工验证未完成"
    case configuration = "书源规则配置有问题"

    public static func classify(_ error: Error) -> ReaderFailure {
        if let header = error as? SourceHeaders.HeaderError {
            switch header {
            case .unsupportedProxy, .unsupportedConnection, .unsupportedHost: return .engine
            case .invalidField: return .configuration
            case .dynamicOrInvalid: return .uncertain
            }
        }
        if let parameter = error as? SourceRuleJSON.ParseError {
            switch parameter {
            case .tooLarge: return .engine
            case .invalid: return .uncertain
            }
        }
        if let error = error as? ReaderInteractionError {
            switch error {
            case .unavailable, .invalid: return .engine
            case .cancelled, .timedOut, .busy, .emptyCode: return .interaction
            }
        }
        if let error = error as? ReaderError {
            switch error {
            case .rule(_, let underlying): return classify(underlying)
            case .unsupported, .paginationLimit: return .engine
            case .configuration, .missing: return .configuration
            default: return .uncertain
            }
        }
        if let error = error as? ScriptRuntime.ScriptError {
            switch error {
            case .unavailable, .tooLarge, .executionLimit, .unsupported: return .engine
            case .failed: return .uncertain
            }
        }
        if let error = error as? SourceDownloadError, case .tooLarge = error { return .engine }
        if error is SourceDownloadError { return .response }
        if error is ReaderResponseError { return .response }
        if let error = error as? SearchResponseError {
            switch error {
            case .api: return .response
            case .challenge: return .interaction
            case .unmatched: return .uncertain
            }
        }
        if error is URLError { return .network }
        return .uncertain
    }

    public static func message(_ error: Error) -> String {
        let category = classify(error)
        let detail = error is URLError ? "请求未完成，请检查网络后重试。" : error.localizedDescription
        return category.rawValue + "\n" + detail + "\n本次失败不能据此认定书源失效。"
    }
}
