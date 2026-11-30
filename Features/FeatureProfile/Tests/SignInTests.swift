import Combine
import CoreDomain
import Foundation
import Testing
@testable import FeatureProfile

/// Аккаунт-сценарий: записывает вызовы, бросает заданные ошибки, успех входа публикует `signedIn`.
@MainActor
final class FakeAccount: Account {
    let subject: CurrentValueSubject<AccountState, Never>
    var calls: [String] = []
    var errors: [String: AccountError] = [:]
    /// Общий журнал с другими фейками — для проверки порядка.
    var log: (String) -> Void = { _ in }

    init(_ state: AccountState = .signedOut) { subject = CurrentValueSubject(state) }

    var state: AccountState { subject.value }
    var statePublisher: AnyPublisher<AccountState, Never> { subject.eraseToAnyPublisher() }
    var userID: String? { if case let .signedIn(user) = state { user.id } else { nil } }

    /// Задержать ответы до `release()` — запрос «в полёте».
    var holding = false
    private var held: [CheckedContinuation<Void, Never>] = []
    var isHeld: Bool { !held.isEmpty }
    func release() {
        holding = false
        held.forEach { $0.resume() }
        held = []
    }

    private func call(_ name: String, _ detail: String = "", signsIn: Bool = false) async throws {
        calls.append(detail.isEmpty ? name : "\(name) \(detail)")
        log(name)
        if holding { await withCheckedContinuation { held.append($0) } }
        if let error = errors[name] { throw error }
        if signsIn { subject.send(.signedIn(UserProfile(id: "u", name: nil))) }
    }

    func createProfile(name: String) async throws { try await call("createProfile", name, signsIn: true) }
    func signInWithApple(appleUserID: String, name: String?) async throws {
        try await call("signInWithApple", "\(appleUserID) \(name ?? "-")", signsIn: true)
    }
    func signOut() async {
        try? await call("signOut")
        subject.send(.signedOut)
    }
    func deleteAccount() async throws {
        try await call("deleteAccount")
        subject.send(.signedOut)
    }
}

final class Box<T> {
    var value: T
    init(_ value: T) { self.value = value }
}

@MainActor
struct SignInTests {
    let account = FakeAccount()
    let finished = Box<[Bool]>([])

    func makeModel(reason: SignInReason = .bookmark, start: SignInStart = .motivation) -> SignInModel {
        let model = SignInModel(account: account, reason: reason, start: start)
        model.onFinish = { [finished] in finished.value.append($0) }
        return model
    }

    @Test func motivationThenNameCreatesProfile() async {
        let model = makeModel()
        #expect(model.state.path == [.motivation])
        model.createProfile()
        #expect(model.state.path == [.motivation, .create])
        model.name = "Алексей"
        await model.submit()
        #expect(account.calls == ["createProfile Алексей"])
        #expect(finished.value == [true])
    }

    @Test func emptyNameIsAllowed() async {
        let model = makeModel(start: .create)
        #expect(model.state.path == [.create])
        await model.submit()
        #expect(account.calls == ["createProfile"])
        #expect(finished.value == [true])
    }

    @Test func saveErrorShowsMessageAndClearsOnEdit() async {
        account.errors["createProfile"] = .unknown
        let model = makeModel(start: .create)
        await model.submit()
        #expect(model.state.error == "Что-то пошло не так. Попробуйте ещё раз")
        #expect(finished.value.isEmpty)
        model.name = "А"
        #expect(model.state.error == nil)
    }

    @Test func appleSignIn() async {
        let model = makeModel()
        await model.signInWithApple { nil } // закрыли лист Apple
        #expect(account.calls.isEmpty && finished.value.isEmpty)
        await model.signInWithApple { throw AccountError.appleUnavailable }
        #expect(model.state.error == "Вход через Apple пока недоступен")
        await model.signInWithApple { AppleCredential(userID: "apple", name: "Алексей") }
        #expect(account.calls == ["signInWithApple apple Алексей"])
        #expect(finished.value == [true])
    }

    @Test func notNowAndDismissFinishOnce() {
        let model = makeModel()
        model.notNow()
        model.dismissed()
        #expect(finished.value == [false])
    }

    @Test func popReturnsToMotivation() {
        let model = makeModel()
        model.createProfile()
        model.didPop(toDepth: 1)
        #expect(model.state.path == [.motivation])
    }

    @Test func reasonTexts() {
        #expect(SignInTexts.reason(.download) == "Выпуски без интернета")
        #expect(SignInTexts.reason(.profile) == nil)
    }
}
