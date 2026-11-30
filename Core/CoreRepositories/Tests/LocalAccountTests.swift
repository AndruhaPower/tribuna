import CoreDomain
import Foundation
import Testing
import UIKit
@testable import CoreRepositories

/// Профиль на устройстве (D44): Keychain, удаление стирает копии в iCloud, закрытый Keychain — не выход.
@MainActor
struct LocalAccountTests {
    final class MemoryStorage: ProfileStorage {
        var data: Data?
        var locked = false
        var failing = false
        func read() throws -> Data? {
            if locked { throw ProfileStorageLocked() }
            return data
        }
        func write(_ data: Data) throws {
            if failing { throw AccountError.unknown }
            self.data = data
        }
        func delete() throws {
            if failing { throw AccountError.unknown }
            data = nil
        }
    }

    func make(_ storage: MemoryStorage, _ cloud: FakeCloud = FakeCloud(), notifications: NotificationCenter = NotificationCenter()) -> LocalAccount {
        LocalAccount(storage: storage, cloud: cloud, cloudKeys: ["user.bookmarks"], notifications: notifications, makeID: { "id1" })
    }

    @Test func createProfileSurvivesRelaunch() async throws {
        let storage = MemoryStorage()
        let account = make(storage)
        #expect(account.state == .signedOut)
        try await account.createProfile(name: "  Алексей ")
        #expect(account.state == .signedIn(UserProfile(id: "id1", name: "Алексей")))
        #expect(make(storage).state == .signedIn(UserProfile(id: "id1", name: "Алексей")))
    }

    @Test func emptyNameIsNil() async throws {
        let account = make(MemoryStorage())
        try await account.createProfile(name: "  ")
        #expect(account.state == .signedIn(UserProfile(id: "id1", name: nil)))
    }

    #if FEATURE_PROFILE2
    /// Смена имени (1.2): тот же id, имя переживает перезапуск; без профиля — ничего.
    @Test func renameKeepsIDAndPersists() async throws {
        let storage = MemoryStorage()
        let account = make(storage)
        try await account.updateName("Пётр")
        #expect(account.state == .signedOut)
        try await account.createProfile(name: "Алексей")
        try await account.updateName(" Пётр ")
        #expect(account.state == .signedIn(UserProfile(id: "id1", name: "Пётр")))
        #expect(make(storage).state == .signedIn(UserProfile(id: "id1", name: "Пётр")))
    }
    #endif

    @Test func deleteClearsKeychainAndCloud() async throws {
        let storage = MemoryStorage()
        let cloud = FakeCloud()
        cloud.values["user.bookmarks"] = Data()
        cloud.values["downloads.wifiOnly"] = true
        let account = make(storage, cloud)
        try await account.createProfile(name: "")
        try await account.deleteAccount()
        #expect(account.state == .signedOut)
        #expect(storage.data == nil)
        #expect(cloud.values["user.bookmarks"] == nil)
        #expect(cloud.values["downloads.wifiOnly"] as? Bool == true)
    }

    @Test func saveFailureKeepsState() async {
        let storage = MemoryStorage()
        storage.failing = true
        let account = make(storage)
        await #expect(throws: AccountError.unknown) { try await account.createProfile(name: "") }
        #expect(account.state == .signedOut)
    }

    @Test func lockedKeychainIsUnknownUntilUnlock() async throws {
        let storage = MemoryStorage()
        storage.data = try JSONEncoder().encode(UserProfile(id: "u", name: nil))
        storage.locked = true
        let notifications = NotificationCenter()
        let account = make(storage, notifications: notifications)
        #expect(account.state == .unknown)
        storage.locked = false
        notifications.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        #expect(account.state == .signedIn(UserProfile(id: "u", name: nil)))
    }

    @Test func appleKeepsNameOnRepeatSignIn() async throws {
        let account = make(MemoryStorage())
        try await account.signInWithApple(appleUserID: "apple", name: "Алексей")
        try await account.signInWithApple(appleUserID: "apple", name: nil)
        #expect(account.state == .signedIn(UserProfile(id: "apple", name: "Алексей")))
    }

    @Test func cloudRemoteMergesAndDeletes() async throws {
        let cloud = FakeCloud()
        let remote = CloudUserDataRemote<Date>(key: "user.bookmarks", cloud: cloud)
        let date = Date(timeIntervalSince1970: 0)
        try await remote.upsert(["a": date, "b": date], userID: "x")
        try await remote.delete(["a"], userID: "y")
        #expect(try await remote.fetch(userID: "z") == ["b": date])
        try await remote.delete(["b"], userID: "x")
        #expect(cloud.values["user.bookmarks"] == nil)
    }

    @Test func avatarIsLocalAndDeletedWithProfile() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("LocalAvatar-\(UUID().uuidString)")
        let account = FakeAccount(user("u1"))
        let store = LocalAvatarStore(account: account, directory: directory)
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0x01])
        try await store.upload(jpeg)
        #expect(LocalAvatarStore(account: FakeAccount(user("u1")), directory: directory).image == jpeg)
        try await store.remove()
        #expect(store.image == nil)
        try await store.upload(jpeg)
        await account.signOut()
        #expect(store.image == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
