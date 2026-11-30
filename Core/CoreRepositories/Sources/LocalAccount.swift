import Combine
import CoreDomain
import Foundation
import Security
import UIKit

/// Где лежит профиль. `read` бросает `ProfileStorageLocked`, пока Keychain не открыт (до первой разблокировки).
protocol ProfileStorage {
    func read() throws -> Data?
    func write(_ data: Data) throws
    func delete() throws
}

struct ProfileStorageLocked: Error {}

/// Профиль в Keychain приложения (первая Keychain-группа, D35): переживает переустановку, на сервер не уходит.
struct KeychainProfileStorage: ProfileStorage {
    private let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.tribuna.profile",
        kSecAttrAccount as String: "local",
    ]

    func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var result: AnyObject?
        switch SecItemCopyMatching(request as CFDictionary, &result) {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        case errSecInteractionNotAllowed: throw ProfileStorageLocked()
        default: throw AccountError.unknown
        }
    }

    func write(_ data: Data) throws {
        try delete()
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw AccountError.unknown }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccountError.unknown }
    }
}

/// Профиль только на устройстве (D44): имя в Keychain, без почты и сервера. Удаление стирает и копии в iCloud KVS.
@MainActor
public final class LocalAccount: Account {
    private let storage: ProfileStorage
    private let cloud: CloudSettings
    private let cloudKeys: [String]
    private let makeID: () -> String
    private let subject: CurrentValueSubject<AccountState, Never>
    private var unlock: AnyCancellable?

    init(storage: ProfileStorage, cloud: CloudSettings, cloudKeys: [String], notifications: NotificationCenter = .default,
         makeID: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        self.storage = storage
        self.cloud = cloud
        self.cloudKeys = cloudKeys
        self.makeID = makeID
        subject = CurrentValueSubject(Self.read(storage))
        if subject.value == .unknown {
            // Запуск в фоне до первой разблокировки: дочитаем, когда Keychain откроется.
            unlock = notifications.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        }
    }

    public var state: AccountState { subject.value }
    public var statePublisher: AnyPublisher<AccountState, Never> { subject.eraseToAnyPublisher() }
    public var userID: String? { if case let .signedIn(user) = state { user.id } else { nil } }

    public func createProfile(name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try save(UserProfile(id: makeID(), name: trimmed.isEmpty ? nil : trimmed))
    }

    public func signInWithApple(appleUserID: String, name: String?) async throws {
        // Тот же Apple ID на этом iPhone — тот же профиль; имя Apple отдаёт только в первый раз, прежнее не теряем.
        if case let .signedIn(user) = state, user.id == appleUserID, name == nil { return }
        try save(UserProfile(id: appleUserID, name: name))
    }

    public func deleteAccount() async throws {
        try storage.delete()
        cloudKeys.forEach { cloud.set(nil, forKey: $0) }
        subject.send(.signedOut)
    }

    private func save(_ user: UserProfile) throws {
        guard let data = try? JSONEncoder().encode(user) else { throw AccountError.unknown }
        try storage.write(data)
        subject.send(.signedIn(user))
    }

    private func reload() {
        let state = Self.read(storage)
        guard state != .unknown else { return }
        unlock = nil
        subject.send(state)
    }

    #if FEATURE_PROFILE2
    /// Смена имени (1.2, D41): тот же профиль, новое имя; пустое — без имени («Болельщик»).
    public func updateName(_ name: String) async throws {
        guard case let .signedIn(user) = state else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try save(UserProfile(id: user.id, name: trimmed.isEmpty ? nil : trimmed))
    }
    #endif

    private static func read(_ storage: ProfileStorage) -> AccountState {
        do {
            guard let data = try storage.read() else { return .signedOut }
            return (try? JSONDecoder().decode(UserProfile.self, from: data)).map(AccountState.signedIn) ?? .signedOut
        } catch {
            // Закрытый Keychain или сбой чтения — не «выход»: иначе чистка стёрла бы загрузки и закладки.
            return .unknown
        }
    }
}

#if FEATURE_PROFILE2
extension LocalAccount: AccountRenaming {}
#endif
