import Foundation

public struct ReaderPage {
    public let html: String
    public let url: URL
    public let status: Int
    public let headers: [String: String]
    public init(html: String, url: URL, status: Int = 200, headers: [String: String] = [:]) {
        self.html = html; self.url = url; self.status = status; self.headers = headers
    }
}
