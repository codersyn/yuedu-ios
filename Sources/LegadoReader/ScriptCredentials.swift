import Foundation
import Security
import CryptoKit

/// Only the current source's login-info string is exposed; scripts cannot select a service or access group.
enum ScriptCredentials {
    private static func query(_ source: String) -> [String: Any] {
        let account = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.codersyn.yuedu.script-login",
                kSecAttrAccount as String: account]
    }
    static func read(_ source: String) throws -> String? {
        var request = query(source)
        request[kSecReturnData as String] = true; request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, data.count <= 65536,
              let value = String(data: data, encoding: .utf8) else { throw failure(status) }
        return value
    }
    static func write(_ source: String, value: String?) throws {
        let request = query(source)
        guard let value else {
            let status = SecItemDelete(request as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
            return
        }
        guard value.utf8.count <= 65536 else { throw ReaderError.unsupported("登录信息超过 64 KiB") }
        let data = Data(value.utf8)
        let status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw failure(status) }
        var insertion = request
        insertion[kSecValueData as String] = data
        insertion[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let result = SecItemAdd(insertion as CFDictionary, nil)
        guard result == errSecSuccess else { throw failure(result) }
    }
    private static func failure(_ status: OSStatus) -> Error {
        NSError(domain: "脚本登录信息存储", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "无法访问应用私有登录信息（状态码 \(status)）"])
    }
}
