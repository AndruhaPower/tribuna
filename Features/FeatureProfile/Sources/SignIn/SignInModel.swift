import Combine
import CoreDomain
import Foundation

/// С какого шага открыть лист профиля.
public enum SignInStart: Sendable {
    case motivation, create
}

/// Шаги листа: мотивация → имя (D44: профиль только на устройстве, без почты и пароля).
enum SignInStep: Equatable {
    case motivation, create
}

struct SignInState: Equatable {
    /// Стек шагов в навигации листа.
    var path: [SignInStep]
    var isLoading = false
    /// Подпись под полями.
    var error: String?
}

enum SignInTexts {
    static let benefits = ["Закладки и напоминания о матчах", "Подписки и новые выпуски", "Закладки и подписки на всех ваших устройствах через iCloud"]

    /// Строка мотивации по поводу; у Профиля — нет.
    static func reason(_ reason: SignInReason) -> String? {
        switch reason {
        case .bookmark, .reminder: "Закладки на матчи и напоминания о начале"
        case .subscription: "Подписки и счётчик новых выпусков"
        case .download: "Выпуски без интернета"
        case .profile: nil
        }
    }

    static func message(_ error: AccountError) -> String {
        switch error {
        case .appleUnavailable: "Вход через Apple пока недоступен"
        case .unknown: "Что-то пошло не так. Попробуйте ещё раз"
        }
    }
}

/// Модель листа профиля (D21, D44): имя и вызовы `Account`. Итог — `onFinish(true)` после создания, `false` — закрыли.
@MainActor
final class SignInModel {
    @Published private(set) var state: SignInState
    var name = "" { didSet { if state.error != nil { state.error = nil } } }
    var onFinish: ((Bool) -> Void)?

    let reason: SignInReason
    private let account: Account
    private var isFinished = false

    init(account: Account, reason: SignInReason, start: SignInStart) {
        self.account = account
        self.reason = reason
        state = SignInState(path: [start == .motivation ? .motivation : .create])
    }

    var step: SignInStep { state.path.last ?? .motivation }

    func createProfile() {
        state.path.append(.create)
        state.error = nil
    }

    func notNow() { finish(false) }

    /// Лист закрыли (жест, «Закрыть»). Профиль создаётся мгновенно — ждать нечего.
    func dismissed() { finish(false) }

    /// Навигация листа вернулась назад («‹» или свайп).
    func didPop(toDepth depth: Int) {
        guard depth < state.path.count, depth > 0 else { return }
        state.path.removeLast(state.path.count - depth)
        state.error = nil
    }

    /// «Создать»: имя необязательно — пустое станет «Болельщик».
    func submit() async {
        guard !state.isLoading else { return }
        await perform { try await account.createProfile(name: name) }
    }

    /// «Войти с Apple»: `authorize` показывает системный лист Apple, nil — человек его закрыл.
    func signInWithApple(_ authorize: () async throws -> AppleCredential?) async {
        guard !state.isLoading else { return }
        await perform {
            guard let credential = try await authorize() else { return }
            try await account.signInWithApple(appleUserID: credential.userID, name: credential.name)
        }
    }

    // MARK: - Внутреннее

    private func perform(_ operation: () async throws -> Void) async {
        state.isLoading = true
        state.error = nil
        do {
            try await operation()
            state.isLoading = false
            if account.userID != nil { finish(true) }
        } catch {
            state.isLoading = false
            state.error = SignInTexts.message(error as? AccountError ?? .unknown)
        }
    }

    private func finish(_ signedIn: Bool) {
        guard !isFinished else { return }
        isFinished = true
        onFinish?(signedIn)
    }
}
