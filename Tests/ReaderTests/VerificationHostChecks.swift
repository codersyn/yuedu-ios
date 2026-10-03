#if VERIFICATION_HOST_CHECK
import Foundation
public struct ReaderPage { let html: String; let url: URL }
public struct ReaderWebOptions { var sourceURLRegex: String? = nil }
enum ReaderError: Error { case unsupported(String), configuration(String), invalidURL }
@main struct VerificationHostChecks {
    static func main() async throws {
        try await Task.detached {
            try VerificationChecks.run { value, message in
                if !value { throw NSError(domain: "VerificationChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
            }
        }.value
    }
}
#endif
