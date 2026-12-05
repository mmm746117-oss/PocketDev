import Foundation
import Security

/// Explicitly saved, endpoint-scoped credentials. Not synchronized or backed up.
enum AgentKeychain {
    private static let service = "com.pocketdev.workspace.coding-agent.v1"
    private static func query(provider:AgentProtocol.Provider,endpoint:String) throws -> [String:Any] {
        let url = try AgentProtocol.endpoint(provider:provider,input:endpoint,model:"credential-scope")
        // Gemini's model is irrelevant to the credential; use the validated base.
        let scope = provider == .gemini ? provider.defaultEndpoint : url.absoluteString
        return [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,
                kSecAttrAccount as String:provider.rawValue + "|" + scope,kSecAttrSynchronizable as String:false]
    }
    static func save(_ key:String,provider:AgentProtocol.Provider,endpoint:String) throws {
        guard (8...512).contains(key.utf8.count), key.utf8.allSatisfy({(33...126).contains($0)}) else { throw AgentProtocol.Failure.credential }
        let q = try query(provider:provider,endpoint:endpoint)
        let value = Data(key.utf8)
        let status = SecItemUpdate(q as CFDictionary,[kSecValueData as String:value] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw Failure(status) }
        var attributes = q
        attributes[kSecValueData as String] = value
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let added = SecItemAdd(attributes as CFDictionary,nil)
        guard added == errSecSuccess else { throw Failure(added) }
    }
    static func load(provider:AgentProtocol.Provider,endpoint:String) throws -> String? {
        var q = try query(provider:provider,endpoint:endpoint)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let key = String(data:data,encoding:.utf8) else { throw Failure(status) }
        return key
    }
    static func remove(provider:AgentProtocol.Provider,endpoint:String) throws {
        let q = try query(provider:provider,endpoint:endpoint)
        let status = SecItemDelete(q as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status) }
    }
    struct Failure: LocalizedError {
        let status:OSStatus
        init(_ status:OSStatus) { self.status = status }
        var errorDescription:String? { "Keychain unavailable (OSStatus \(status)). Session-only keys remain supported." }
    }
}
