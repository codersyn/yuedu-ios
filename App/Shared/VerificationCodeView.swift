import SwiftUI
import LegadoImport
import LegadoReader

@MainActor
final class ReaderVerificationSession: ObservableObject, Identifiable {
    nonisolated let id: UUID
    let request: ReaderVerificationRequest
    @Published var image: UIImage?
    @Published var code = ""
    @Published var loading = true
    @Published var error = ""
    private let completion: ReaderInteraction.VerificationCompletion
    private var cookies: [HTTPCookie]
    private var finished = false
    private var generation = UUID()
    private var work: Task<Void, Never>?
    private var attempts = 0
    var host: String {
        if case .remote(let value) = request.image { return value.url?.host ?? "" }
        return "书源提供的验证码图片"
    }
    init(request: ReaderVerificationRequest, completion: @escaping ReaderInteraction.VerificationCompletion) {
        self.request = request; id = request.id; self.completion = completion
        cookies = request.cookies
        reload()
    }
    func reload() {
        guard !finished, request.isActive else { return }
        guard attempts < 8 else { finish(.failure(ReaderError.unsupported("验证码图片加载超过 8 次"))); return }
        attempts += 1
        work?.cancel(); generation = UUID()
        let expected = generation, input = request.image, snapshot = cookies, timeout = request.timeout
        loading = true; image = nil; error = ""; code = ""
        work = Task { [weak self] in
            do {
                let value = await Task.detached(priority: .userInitiated) {
                    let jar = URLSessionConfiguration.ephemeral.httpCookieStorage!
                    for cookie in snapshot { jar.setCookie(cookie) }
                    let result: Result<CGImage, Error> = Result {
                        let data: Data
                        switch input {
                        case .embedded(let bytes): data = bytes
                        case .remote(var address):
                            address.cachePolicy = .reloadIgnoringLocalCacheData
                            data = try SourceDownload.pageSynchronously(address, timeout: min(15, timeout), cookieStorage: jar,
                                maximumBytes: ReaderVerificationImage.maximumBytes).data
                        }
                        return try ReaderVerificationImage.decode(data)
                    }
                    return (result, jar.cookies ?? [])
                }.value
                guard let self, !Task.isCancelled, !finished, request.isActive, generation == expected else { return }
                cookies = value.1
                image = UIImage(cgImage: try value.0.get()); loading = false
            } catch {
                guard let self, !Task.isCancelled, !finished, request.isActive, generation == expected else { return }
                self.error = ReaderFailure.message(error); loading = false
            }
        }
    }
    func submit() {
        guard !finished, request.isActive, !loading, image != nil else { return }
        do {
            let text = try ReaderVerificationResult.checkedText(code)
            finish(.success(ReaderVerificationResult(text: text, cookies: cookies)))
        } catch { self.error = error.localizedDescription }
    }
    func cancel() { finish(.failure(ReaderInteractionError.cancelled)) }
    private func finish(_ result: Result<ReaderVerificationResult, Error>) {
        guard !finished else { return }
        finished = true; generation = UUID(); work?.cancel(); completion(result)
    }
}

struct VerificationCodeView: View {
    @ObservedObject var session: ReaderVerificationSession
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Text(session.host).font(.caption).foregroundColor(.secondary)
                if session.loading { ProgressView("验证码加载中…") }
                if let image = session.image {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        .accessibilityLabel("图片验证码")
                    TextField("输入图片中的验证码", text: $session.code)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder).submitLabel(.done).onSubmit { session.submit() }
                }
                if !session.error.isEmpty { Text(session.error).font(.footnote).foregroundColor(.secondary) }
                Button("重新加载图片") { session.reload() }.disabled(session.loading)
                Spacer()
            }.padding()
                .navigationTitle("图片验证码").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { session.cancel() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("提交") { session.submit() }.disabled(session.loading || session.image == nil)
                    }
                }
        }.onDisappear { session.cancel() }
    }
}
