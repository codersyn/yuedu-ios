import Foundation

extension ReaderTests {
    static func executionBudgets() throws {
        for code in [
            "while(true){}",
            "try{while(true){}}catch(e){}'fallback';",
            "({get __html(){while(true){}}});",
            "({toJSON:function(){while(true){}}});"
        ] {
            let start = Date()
            do { _ = try ScriptRuntime.evaluate(code); throw NSError(domain: "CPU budget silently accepted", code: 1) }
            catch ScriptRuntime.ScriptError.executionLimit {
                try check(Date().timeIntervalSince(start) < 3 && ReaderFailure.classify(ScriptRuntime.ScriptError.executionLimit) == .engine,
                          "Only the actual watchdog callback proves an engine execution limit")
            }
            try check(ScriptRuntime.evaluate("1+2") as? Int == 3, "Expired callback never poisons the next VM")
        }
        do { _ = try ScriptRuntime.evaluate("'main must not run'", library: "try{while(true){}}catch(e){}"); throw NSError(domain: "Library CPU budget swallowed", code: 1) }
        catch ScriptRuntime.ScriptError.executionLimit { }
        let response: [String: Any] = ["url": "https://cpu.invalid/", "body": "body", "code": 200, "headers": [String: String]()]
        do { _ = try ScriptRuntime.evaluate("({toJSON:function(){while(true){}}})", result: response, bindings: ["__checkResponse": true]); throw NSError(domain: "Response CPU budget swallowed", code: 1) }
        catch ScriptRuntime.ScriptError.executionLimit { }
        for library in ["", "throw new Error('JavaScript execution terminated.');"] {
            do { _ = try ScriptRuntime.evaluate("throw new Error('JavaScript execution terminated.');", library: library); throw NSError(domain: "Ordinary same-text error accepted", code: 1) }
            catch let error as ScriptRuntime.ScriptError {
                guard case .failed = error else { throw error }
                try check(ReaderFailure.classify(error) == .uncertain, "A script-supplied timeout message does not prove CPU expiry")
            }
        }
        try check(ScriptRuntime.evaluate("try{throw new Error('JavaScript execution terminated.')}catch(e){'recovered'}") as? String == "recovered", "Ordinary caught errors remain recoverable")
        print("PASS actual JS CPU callbacks across main/library/result/response/catch, ordinary same-text errors and fresh VM isolation")
    }
}
