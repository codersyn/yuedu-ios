import Foundation

enum URLScripts {
    enum Segment { case literal(String), script(String) }

    static func containsScript(_ input: String) -> Bool {
        RuleSyntax.firstScript(input) != nil
    }

    static func segments(_ input: String) throws -> [Segment] {
        var remaining = input, output: [Segment] = []
        while !remaining.isEmpty {
            guard output.count < 64 else { throw ReaderError.unsupported("URL 脚本链超过 64 段") }
            guard let script = RuleSyntax.firstScript(remaining) else { output.append(.literal(remaining)); break }
            if !script.prefix.isEmpty { output.append(.literal(script.prefix)) }
            output.append(.script(script.code)); remaining = script.suffix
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
