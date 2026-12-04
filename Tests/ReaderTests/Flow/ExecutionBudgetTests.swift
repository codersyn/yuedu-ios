import Foundation
import Darwin
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func hostListExecutionBudgets() throws {
        func burn() throws {
            func cpu() throws -> Double {
                var time = timespec()
                guard clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time) == 0 else { throw ScriptRuntime.ScriptError.unavailable }
                return Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000
            }
            let end = try cpu() + 0.6
            while try cpu() < end { }
        }
        let calls = ["java.getStringList('fixture','input')", "java.getElements('fixture')",
                     "org.jsoup.Jsoup.parse('input').select('fixture')"]
        for code in calls.prefix(2) {
            for caught in [false, true] {
                do {
                    _ = try ScriptRuntime.evaluate(caught ? "try{" + code + "}catch(e){}'accepted'" : code,
                        strings: { _, _, _, _ in try burn(); return ["first", "second"] },
                        elements: { _, _, _, _ in try burn(); return ["<b>first</b>", "<b>second</b>"] })
                    throw NSError(domain: "Host list CPU expiry accepted", code: 1)
                } catch ScriptRuntime.ScriptError.executionLimit { }
                try check(ScriptRuntime.evaluate("1+2") as? Int == 3, "Host list expiry preserves the next VM")
            }
        }
        for caught in [false, true] {
            var outerCalls = 0
            let code = calls[2]
            let value = try ScriptRuntime.evaluate(caught ? "try{" + code + "}catch(e){}'accepted'" : code,
                strings: { _, _, _, _ in outerCalls += 1; try burn(); return ["first", "second"] },
                elements: { _, _, _, _ in outerCalls += 1; try burn(); return ["<b>first</b>", "<b>second</b>"] })
            try check(outerCalls == 0, "Explicit Jsoup document does not call unrelated outer rule providers")
            try check(caught ? value as? String == "accepted" : (value as? [Any])?.isEmpty == true, "Original empty explicit CSS selection")
            let loop = "var d=org.jsoup.Jsoup.parse('<p>x</p>'.repeat(8000));while(true){" + (caught ? "try{d.select('p')}catch(e){}" : "d.select('p');") + "}"
            do { _ = try ScriptRuntime.evaluate(loop); throw NSError(domain: "Native Jsoup CPU expiry accepted", code: 1) }
            catch ScriptRuntime.ScriptError.executionLimit { }
            try check(ScriptRuntime.evaluate("1+2") as? Int == 3, "Independent Jsoup expiry preserves the next VM")
        }
        let library = "JSON.parse=function(){throw new Error('source parser must not decode host lists')};"
        try check(ScriptRuntime.evaluate("java.getStringList('fixture','input')", library: library,
            strings: { _, _, _, _ in ["first\n\"quoted\"", "第二项😀"] }) as? [String] == ["first\n\"quoted\"", "第二项😀"],
                  "Host string lists preserve text and the trusted decoder")
        try check(ScriptRuntime.evaluate("java.getElements('fixture').toArray()", library: library,
            elements: { _, _, _, _ in ["<b>first</b>", "<b>第二项😀</b>"] }) as? [String] == ["<b>first</b>", "<b>第二项😀</b>"],
                  "Host element lists retain collection wrappers and the trusted decoder")
        print("PASS host string/element/Jsoup list CPU expiry, catch isolation, fresh VM and trusted list decoding")
    }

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

    static func cumulativeExecutionBudgets() throws {
        try hostListExecutionBudgets()
        func cpu() throws -> Double {
            var value = timespec()
            guard clock_gettime(CLOCK_THREAD_CPUTIME_ID, &value) == 0 else { throw NSError(domain: "Thread CPU unavailable in budget regression", code: 1) }
            return Double(value.tv_sec) + Double(value.tv_nsec) / 1_000_000_000
        }
        func burn(_ seconds: Double) throws -> String {
            let end = try cpu() + seconds
            while try cpu() < end { }
            return "burned"
        }
        let response: [String: Any] = ["url": "https://cpu.invalid/", "body": "fixture", "code": 200, "headers": [String: String]()]
        let cases: [(String, String, String, Bool)] = [
            ("library-main", "java.getString('burn');", "java.getString('burn');'accepted'", false),
            ("normalization", "", "java.getString('burn');var reads=0;({get __html(){if(reads++===0)java.getString('burn');return 'accepted';}})", false),
            ("stringify", "", "java.getString('burn');({toJSON:function(){java.getString('burn');return 'accepted';}})", false),
            ("response", "", "java.getString('burn','fixture');({toJSON:function(){java.getString('burn','fixture');return {body:'accepted'};}})", true),
            ("caught-main", "java.getString('burn');", "try{java.getString('burn')}catch(e){}'accepted'", false)
        ]
        for (name, library, code, checkResponse) in cases {
            var calls = 0
            do {
                _ = try ScriptRuntime.evaluate(code, result: checkResponse ? response : "", bindings: ["__checkResponse": checkResponse],
                    library: library, extract: { _, _, _, _ in calls += 1; return try burn(0.28) })
                throw NSError(domain: "Cumulative CPU accepted: " + name, code: 1)
            } catch ScriptRuntime.ScriptError.executionLimit {
                try check(calls == 2, "Both individually bounded stages executed: " + name)
                try check(ReaderFailure.classify(ScriptRuntime.ScriptError.executionLimit) == .engine, "Cumulative CPU is engine evidence")
            }
            try check(ScriptRuntime.evaluate("1+2") as? Int == 3, "Cumulative expiry never poisons the next VM")
        }
        let spin = "var end=Number(java.getString('clock'))+0.28;while(Number(java.getString('clock'))<end){};"
        do {
            _ = try ScriptRuntime.evaluate(spin + "'accepted'", library: spin, extract: { _, _, _, _ in String(try cpu()) })
            throw NSError(domain: "Separate JS entries obtained fresh CPU budgets", code: 1)
        } catch ScriptRuntime.ScriptError.executionLimit { }
        try check(ScriptRuntime.evaluate("java.getString('burn');'accepted'", library: "java.getString('burn');",
            extract: { _, _, _, _ in try burn(0.08) }) as? String == "accepted", "Work below the cumulative limit succeeds")
        let start = Date()
        try check(ScriptRuntime.evaluate("java.getString('wait');'accepted'", library: "java.getString('wait');",
            extract: { _, _, _, _ in Thread.sleep(forTimeInterval: 0.3); return "waited" }) as? String == "accepted",
                  "Host waiting is excluded from thread CPU")
        try check(Date().timeIntervalSince(start) >= 0.6, "The successful wait actually exceeds the CPU limit in wall time")
        print("PASS cumulative JS/native CPU across library, main, normalization, JSON and response, catch isolation and waiting")
    }
}
