import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func jsoupStandalone() throws {
        let result = try ScriptRuntime.evaluate(#"var d=org.jsoup.Jsoup.parse('<form id="searchForm"><input name="act" value="token"><p>A <b>B</b></p></form>','https://form.invalid/');var f=d.select('#searchForm');[f.select('[name=act]').attr('value'),f.select('p').text(),f.select('missing').attr('value'),f.select('p').html().indexOf('<b>B</b>')>=0,org.jsoup.Jsoup.parse('<a href="/book">书</a>','https://form.invalid/').select('a').attr('abs:href')];"#) as! [Any]
        try check(result[0] as? String == "token" && result[1] as? String == "A B" && result[2] as? String == ""
                  && result[3] as? Bool == true && result[4] as? String == "https://form.invalid/book", "Explicit Jsoup document methods work without a rule extraction context")
        let recovered = try ScriptRuntime.evaluate(#"try{org.jsoup.Jsoup.parse('<p>text</p>').select('[')}catch(e){'recovered'}"#)
        try check(recovered as? String == "recovered", "An ordinary invalid CSS selector remains catchable")
        let duplicates = try ScriptRuntime.evaluate(#"var d=org.jsoup.Jsoup.parse('<div class=parent><span class=child>x</span><span class=child>x</span></div>');[d.select('.parent,.child').select('span').length,d.select('span').select('span').length];"#) as! [Int]
        try check(duplicates == [2, 2], "Collection select deduplicates node identity while preserving identical sibling markup")
        do { _ = try ScriptRuntime.evaluate(#"org.jsoup.Jsoup.parse('<p>text</p>');java.getElements('p')"#); throw NSError(domain: "Jsoup unexpectedly changed the rule context", code: 1) }
        catch ScriptRuntime.ScriptError.failed { }
        for code in [#"org.jsoup.Jsoup.parse('<p>x</p>'.repeat(10001)).select('p')"#,
                     #"try{org.jsoup.Jsoup.parse('<p>x</p>'.repeat(10001)).select('p')}catch(e){'fallback'}"#] {
            do { _ = try ScriptRuntime.evaluate(code); throw NSError(domain: "Standalone Jsoup node cap ignored", code: 1) }
            catch { try check(ReaderFailure.classify(error) == .engine, "Standalone Jsoup retains node and CPU boundaries even when caught") }
        }
        print("PASS independent Jsoup document CSS/text/html/attr, original base, ordinary recovery and retained node/CPU limits")
    }
}
