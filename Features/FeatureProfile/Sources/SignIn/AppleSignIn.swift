import AuthenticationServices
import CoreDomain
import SnapKit
import UIKit

/// Ответ Apple для профиля на устройстве (D44): стабильный id пользователя Apple, имя — только при первом входе.
/// Токен на сервер не уходит — сервера нет.
struct AppleCredential: Equatable {
    let userID: String
    let name: String?
}

/// Системный лист «Войти с Apple». Без capability `com.apple.developer.applesignin` у подписи Apple отвечает ошибкой —
/// это `AccountError.appleUnavailable`; закрытый лист — nil.
@MainActor
final class AppleSignIn: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private let anchor: UIWindow
    private var continuation: CheckedContinuation<ASAuthorization, any Error>?
    private var controller: ASAuthorizationController?

    private init(anchor: UIWindow) { self.anchor = anchor }

    static func authorize(from window: UIWindow) async throws -> AppleCredential? {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        // Почту не просим: профиль хранит только имя.
        request.requestedScopes = [.fullName]
        let flow = AppleSignIn(anchor: window)
        let authorization: ASAuthorization
        do {
            authorization = try await withCheckedThrowingContinuation { continuation in
                flow.continuation = continuation
                let controller = ASAuthorizationController(authorizationRequests: [request])
                controller.delegate = flow // слабая ссылка: держим flow и контроллер до ответа
                controller.presentationContextProvider = flow
                flow.controller = controller
                controller.performRequests()
            }
            flow.controller = nil
        } catch let error as ASAuthorizationError where error.code == .canceled {
            flow.controller = nil
            return nil
        } catch {
            flow.controller = nil
            throw AccountError.appleUnavailable
        }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        else { throw AccountError.appleUnavailable }
        let name = credential.fullName.map { PersonNameComponentsFormatter().string(from: $0) }
        return AppleCredential(userID: credential.user, name: name?.isEmpty == false ? name : nil)
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        MainActor.assumeIsolated { finish(.success(authorization)) }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: any Error) {
        MainActor.assumeIsolated { finish(.failure(error)) }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated { anchor }
    }

    private func finish(_ result: Result<ASAuthorization, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

/// Системная кнопка Apple в размер пилюль листа (50 pt, полное скругление); тёмная тема — белая кнопка.
/// Скрыта, пока вход через Apple выключен в сборке (`TribunaSignInWithApple`, D38): в стеке скрытая кнопка места не занимает.
@MainActor func appleButton(action: @escaping (UIWindow) -> Void) -> UIControl {
    let button = ASAuthorizationAppleIDButton(authorizationButtonType: .continue, authorizationButtonStyle: .white)
    button.isHidden = Bundle.main.object(forInfoDictionaryKey: "TribunaSignInWithApple") as? Bool != true
    button.cornerRadius = WidePillButton.height / 2
    button.snp.makeConstraints { $0.height.equalTo(WidePillButton.height) }
    button.addAction(UIAction { [weak button] _ in
        if let window = button?.window { action(window) }
    }, for: .touchUpInside)
    return button
}
