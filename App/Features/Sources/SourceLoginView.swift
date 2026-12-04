import SwiftUI
import LegadoImport
import LegadoReader

@MainActor
struct SourceLoginView: View {
    let reader: BookReader
    @ObservedObject var browser: ReaderBrowserController
    @State private var rows: [SourceLoginRow] = []
    @State private var values: [String: String] = [:]
    @State private var message = ""
    @State private var busy = false
    @State private var initialized = false
    @State private var work: Task<Void, Never>?
    var body: some View {
        Form {
            ForEach(rows) { row in
                switch row.type {
                case "text": TextField(row.name, text: binding(row.name)).textInputAutocapitalization(.never).autocorrectionDisabled()
                case "password": SecureField(row.name, text: binding(row.name)).textInputAutocapitalization(.never).autocorrectionDisabled()
                case "button":
                    if let action = row.action, let url = try? SourceLink.resolve(action) { Link(row.name, destination: url) }
                    else { Button(row.name) { run(row.action) }.disabled(row.action == nil) }
                default: EmptyView()
                }
            }.disabled(busy)
            Section {
                Button("登录") { run(nil) }.disabled(busy || !initialized)
                if busy { ProgressView("正在处理…"); Button("取消") { work?.cancel() } }
                if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.secondary) }
                if !browser.notice.isEmpty { Text(browser.notice).font(.footnote) }
            }
        }.navigationTitle("书源登录")
            .task {
                guard !initialized else { return }
                do { rows = try reader.loginRows(); values = try reader.loginValues(); initialized = true }
                catch { message = ReaderFailure.message(error) }
            }
            .onDisappear { work?.cancel() }
    }
    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }
    private func run(_ action: String?) {
        busy = true; message = ""; browser.notice = ""
        let submitted = values
        work = Task {
            defer { busy = false }
            do { try await reader.login(values: submitted, action: action); message = "操作已执行，可返回搜索并检测阅读。" }
            catch { message = ReaderFailure.message(error) }
        }
    }
}
