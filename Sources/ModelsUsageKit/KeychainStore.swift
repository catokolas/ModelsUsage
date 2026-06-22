import Foundation
import Security

/// Tiny wrapper over a single Keychain generic-password item, used to
/// hold the KIX bearer token out of the plaintext settings file.
public struct KeychainStore: Sendable {
    public let service: String
    public let account: String

    public init(
        service: String = "dev.local.ModelsUsage",
        account: String = "kix-token"
    ) {
        self.service = service
        self.account = account
    }

    /// Read the stored secret, or nil if absent.
    public func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8)
        else { return nil }
        return string
    }

    /// Store (or replace) the secret. An empty/whitespace-only value
    /// deletes the item instead.
    ///
    /// The item is always recreated (delete + add) with an access policy
    /// that trusts *any* application, so reads never trigger the Keychain
    /// "wants to use confidential information" prompt — important under
    /// ad-hoc signing, where the binary's signature changes every build
    /// and the default per-app ACL would prompt (twice, for the ACL
    /// update) on each new build. Trade-off: any process running as this
    /// user can read the token; acceptable for a local API token and
    /// strictly better than storing it as plaintext in settings.json.
    @discardableResult
    public func save(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return delete() }

        // Recreate so the open-access policy applies even to items left
        // over from an earlier build that used the default per-app ACL.
        delete()

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(trimmed.utf8),
        ]
        if let access = openAccess() {
            query[kSecAttrAccess as String] = access
        }
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    /// Build a `SecAccess` whose decrypt ACL trusts all applications (a
    /// `nil` application list), so reading the item never prompts.
    private func openAccess() -> SecAccess? {
        var access: SecAccess?
        guard SecAccessCreate(service as CFString, nil, &access) == errSecSuccess,
              let access else { return nil }
        if let acls = SecAccessCopyMatchingACLList(
            access, kSecACLAuthorizationDecrypt) as? [SecACL] {
            for acl in acls {
                // nil application list => any application may use the item
                // without the user being prompted.
                SecACLSetContents(acl, nil, "" as CFString,
                                  SecKeychainPromptSelector(rawValue: 0))
            }
        }
        return access
    }

    @discardableResult
    public func delete() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
