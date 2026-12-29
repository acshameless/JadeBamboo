import Foundation
import Security

public enum KeychainError: LocalizedError, Equatable, Sendable {
    case encodingFailed
    case osStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return L10n.t("err_keychain_encoding")
        case .osStatus(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return String(format: L10n.t("err_keychain_osstatus"), status, message)
            }
            return String(format: L10n.t("err_keychain_osstatus_short"), status)
        }
    }
}

public protocol SecretStoring: Sendable {
    func readSecret(account: String) -> Result<String?, KeychainError>
    func saveSecret(_ value: String, account: String) -> Result<Void, KeychainError>
    func deleteSecret(account: String) -> Result<Void, KeychainError>
}

/// Testable seam over macOS Security.framework SecItem* functions (REL-P1-25).
public protocol SecItemClient: Sendable {
    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus
    func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    func delete(_ query: CFDictionary) -> OSStatus
}

public struct SystemSecItemClient: SecItemClient {
    public init() {}
    public func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        SecItemCopyMatching(query, result)
    }
    public func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
        SecItemUpdate(query, attributesToUpdate)
    }
    public func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        SecItemAdd(attributes, result)
    }
    public func delete(_ query: CFDictionary) -> OSStatus {
        SecItemDelete(query)
    }
}

/// Keychain-backed secret storage using kSecAttrAccessibleWhenUnlockedThisDeviceOnly.
public final class KeychainSecretStore: SecretStoring, Sendable {
    private let service: String
    private let client: SecItemClient

    public init(service: String = "com.voiceinput.app", client: SecItemClient = SystemSecItemClient()) {
        self.service = service
        self.client = client
    }

    public func readSecret(account: String) -> Result<String?, KeychainError> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = client.copyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return .success(nil)
        }
        guard status == errSecSuccess else {
            return .failure(.osStatus(status))
        }
        guard let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return .failure(.encodingFailed)
        }
        return .success(string)
    }

    public func saveSecret(_ value: String, account: String) -> Result<Void, KeychainError> {
        guard let data = value.data(using: .utf8) else {
            return .failure(.encodingFailed)
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = client.update(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return .success(())
        }

        // Only attempt SecItemAdd when the item does not yet exist; propagate all other errors.
        guard updateStatus == errSecItemNotFound else {
            return .failure(.osStatus(updateStatus))
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let addStatus = client.add(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return .success(())
        }
        // I6-FILE-P3-02: Retry SecItemUpdate once if a concurrent writer created the item in between.
        if addStatus == errSecDuplicateItem {
            let retryStatus = client.update(query as CFDictionary, attributesToUpdate as CFDictionary)
            if retryStatus == errSecSuccess {
                return .success(())
            }
            return .failure(.osStatus(retryStatus))
        }
        return .failure(.osStatus(addStatus))
    }

    public func deleteSecret(account: String) -> Result<Void, KeychainError> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = client.delete(query as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound {
            return .success(())
        }
        return .failure(.osStatus(status))
    }
}
