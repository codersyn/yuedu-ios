#if REGEX_HOST_CHECK
import Foundation

@main struct RegexHostChecks {
    static func main() throws {
        try RegexRuleChecks.run()
        print("PASS native replacement matches 104 original JDK cases and bounded failure paths")
    }
}
#endif
