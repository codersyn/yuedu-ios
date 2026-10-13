import Foundation

enum ReaderResponseError: Error, LocalizedError {
    case expectedJSON
    var errorDescription: String? {
        "规则需要 JSON 数据，但本次响应为空白或其他格式。请检查接口、访问验证和请求配置。"
    }
}

public enum ReaderError: Error, LocalizedError {
    case unsupported(String)
    case configuration(String)
    case rule(String, Error)
    case missing(String)
    case invalidURL
    case empty(String)
    case paginationLimit
    case encoding
    public var errorDescription: String? {
        switch self {
        case .rule(let field, let reason): return "\(field)：\(reason.localizedDescription)"
        case .unsupported(let field): return "暂不支持这条书源规则：\(field)。"
        case .configuration(let field): return "书源规则配置有问题：\(field)。"
        case .missing(let field): return "书源缺少必要规则：\(field)。"
        case .invalidURL: return "规则没有得到有效的 HTTP／HTTPS 地址。"
        case .empty(let stage): return "\(stage)没有解析出内容，请检查书源规则或网站状态。"
        case .paginationLimit: return "分页出现循环或超过 10 页，已停止，避免显示不完整内容。"
        case .encoding: return "页面内容与声明的字符编码不匹配，无法可靠解码。"
        }
    }
}
