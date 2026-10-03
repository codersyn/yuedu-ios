#if SOURCE_RATE_HOST_CHECK
import Foundation
enum ReaderError: Error { case unsupported(String), configuration(String) }
@main
struct SourceRateHostChecks {
    static func main() async throws {
        let count = try SourceRateChecks.reference()
        try await SourceRateChecks.waits()
        print("PASS native source rate: \(count) original Kotlin actions, asynchronous/blocking cancellation, full waits and budgets")
    }
}
#endif
