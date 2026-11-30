import Combine

/// Локальный профиль (D44): хранится только на устройстве. Имя может быть пустым — показываем «Болельщик».
public struct UserProfile: Sendable, Equatable, Codable {
    public let id: String
    public let name: String?

    public init(id: String, name: String?) {
        self.id = id
        self.name = name
    }
}

public enum AccountState: Sendable, Equatable {
    /// Профиль ещё не прочитать (Keychain до первой разблокировки); для ворот — как `signedOut`, ничего не чистим.
    case unknown
    case signedOut
    case signedIn(UserProfile)
}

public enum AccountError: Error, Equatable, Sendable {
    /// Не удалось сохранить или удалить профиль на устройстве.
    case unknown
    /// Apple не дал вход (нет capability «Sign in with Apple» у подписи).
    case appleUnavailable
}

/// Повод показать лист профиля — от него зависит строка мотивации.
public enum SignInReason: Sendable, Equatable {
    case bookmark, reminder, subscription, download, profile
}

/// Профиль на устройстве (D44): без сервера и почты — данные пользователя не покидают iPhone (кроме его iCloud).
@MainActor public protocol Account: AnyObject {
    var state: AccountState { get }
    var statePublisher: AnyPublisher<AccountState, Never> { get }
    /// nil без профиля.
    var userID: String? { get }
    /// Создать профиль с именем (пустое — без имени). Успех — `signedIn`.
    func createProfile(name: String) async throws
    /// Профиль из входа через Apple: `appleUserID` стабилен для Apple ID, имя Apple отдаёт только при первом входе.
    func signInWithApple(appleUserID: String, name: String?) async throws
    /// Удалить профиль и всё, что с ним связано. Успех — `signedOut`.
    func deleteAccount() async throws
}
