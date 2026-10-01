import Foundation

enum URLScripts {
    enum Segment { case literal(String), script(String) }

    static func containsScript(_ input: String) -> Bool {
        RuleSyntax.split(input, by: "<js>", limit: 2).count == 2 ||
        RuleSyntax.split(input, by: "@js:", limit: 2).count == 2
    }

    static func segments(_ input: String) throws -> [Segment] {
        var remaining = input, output: [Segment] = []
        while !remaining.isEmpty {
            guard output.count < 64 else { throw ReaderError.unsupported("URL 脚本链超过 64 段") }
            let tagged = RuleSyntax.split(remaining, by: "<js>", limit: 2)
            let inline = RuleSyntax.split(remaining, by: "@js:", limit: 2)
            let useInline = inline.count == 2 && (tagged.count == 1 || inline[0].utf8.count < tagged[0].utf8.count)
            guard tagged.count == 2 || useInline else { output.append(.literal(remaining)); break }
            let parts = useInline ? inline : tagged
            if !parts[0].isEmpty { output.append(.literal(parts[0])) }
            if useInline { output.append(.script(parts[1])); break }
            let closing = RuleSyntax.split(parts[1], by: "</js>", limit: 2)
            guard closing.count == 2 else { throw ReaderError.unsupported("URL JS 标签未闭合") }
            output.append(.script(closing[0])); remaining = closing[1]
        }
        return output
    }

    static func evaluate(_ input: String, base: URL, bindings: [String: Any], context: RuleContext) throws -> String {
        var result = input
        for segment in try segments(input) {
            switch segment {
            case .literal(let text):
                let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { result = text.replacingOccurrences(of: "@result", with: result) }
            case .script(let code):
                result = try HTMLRules.scriptString(ScriptRuntime.evaluate(code, result: result,
                    baseURL: base.absoluteString, bindings: bindings, library: context.library,
                    libraryLoader: context.libraryLoader, variables: context.variables, network: context.network,
                    cookies: context.cookies, interaction: context.interaction))
            }
            guard result.utf8.count <= 1024 * 1024 else { throw ReaderError.unsupported("URL 脚本输出超过 1 MiB") }
        }
        return result
    }
}
