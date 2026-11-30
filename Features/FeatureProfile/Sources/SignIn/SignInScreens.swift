import Combine
import CoreUI
import SnapKit
import UIKit

/// Шаг «Мотивация»: «Сохраните своё», строка по поводу, три пункта, «Создать профиль» / «Не сейчас».
final class MotivationViewController: UIViewController {
    private let model: SignInModel
    private let errorLabel = UILabel()
    private var buttons: [UIControl] = []
    private var cancellables: Set<AnyCancellable> = []

    init(model: SignInModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не используется") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.background
        let title = screenTitle("Сохраните своё")
        let stack = UIStackView(arrangedSubviews: [title])
        stack.axis = .vertical
        stack.spacing = 10
        if let reason = SignInTexts.reason(model.reason) {
            stack.addArrangedSubview(subtitle(reason))
        }
        stack.setCustomSpacing(28, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(benefitsView())

        let create = WidePillButton("Создать профиль", style: .accent)
        create.addAction(UIAction { [weak self] _ in self?.model.createProfile() }, for: .touchUpInside)
        let notNow = textButton("Не сейчас")
        notNow.addAction(UIAction { [weak self] _ in self?.model.notNow() }, for: .touchUpInside)
        let apple = appleButton { [weak self] window in self?.signInWithApple(from: window) }
        errorLabel.font = Typography.text(14, .medium)
        errorLabel.textColor = Palette.destructive
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        self.buttons = [apple, create, notNow]
        let buttons = UIStackView(arrangedSubviews: [errorLabel] + self.buttons)
        buttons.axis = .vertical
        buttons.spacing = 12
        model.$state.sink { [weak self] in self?.render($0) }.store(in: &cancellables)

        [stack, buttons].forEach(view.addSubview)
        stack.snp.makeConstraints {
            $0.top.equalTo(view.safeAreaLayoutGuide).offset(16)
            $0.leading.trailing.equalToSuperview().inset(20)
        }
        buttons.snp.makeConstraints {
            $0.top.greaterThanOrEqualTo(stack.snp.bottom).offset(24)
            $0.leading.trailing.equalToSuperview().inset(20)
            $0.bottom.equalTo(view.safeAreaLayoutGuide).inset(8)
        }
    }

    private func render(_ state: SignInState) {
        guard state.path.last == .motivation else { return }
        if let error = state.error, error != errorLabel.text {
            UIAccessibility.post(notification: .announcement, argument: error)
        }
        errorLabel.text = state.error
        errorLabel.isHidden = state.error == nil
        buttons.forEach { $0.isEnabled = !state.isLoading }
    }

    private func signInWithApple(from window: UIWindow) {
        Task { await model.signInWithApple { try await AppleSignIn.authorize(from: window) } }
    }
}

/// Шаг «Создать профиль»: имя (необязательно) и «Создать». Профиль хранится только на этом устройстве (D44).
final class FormViewController: UIViewController, UITextFieldDelegate {
    private let model: SignInModel
    private let field = FormField(placeholder: "Имя")
    private let errorLabel = UILabel()
    private var submitButton: WidePillButton!
    private var appleControl: UIControl?
    private var cancellables: Set<AnyCancellable> = []

    init(model: SignInModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не используется") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.background
        let stack = UIStackView(arrangedSubviews: [screenTitle("Создать профиль"), subtitle("Профиль хранится только на этом устройстве")])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(24, after: stack.arrangedSubviews.last!)

        field.textContentType = .name
        field.autocapitalizationType = .words
        field.returnKeyType = .done
        field.delegate = self
        field.text = model.name
        field.addAction(UIAction { [weak self] _ in self?.model.name = self?.field.text ?? "" }, for: .editingChanged)
        stack.addArrangedSubview(field)
        stack.addArrangedSubview(caption("Необязательно"))
        errorLabel.font = Typography.text(14, .medium)
        errorLabel.textColor = Palette.destructive
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        stack.addArrangedSubview(errorLabel)

        submitButton = WidePillButton("Создать", style: .accent)
        submitButton.addAction(UIAction { [weak self] _ in self?.submit() }, for: .touchUpInside)
        stack.setCustomSpacing(20, after: errorLabel)
        stack.addArrangedSubview(submitButton)
        let apple = appleButton { [weak self] window in
            guard let self else { return }
            view.endEditing(true)
            Task { await self.model.signInWithApple { try await AppleSignIn.authorize(from: window) } }
        }
        stack.setCustomSpacing(20, after: submitButton)
        stack.addArrangedSubview(apple)
        appleControl = apple

        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)
        scroll.addSubview(stack)
        scroll.snp.makeConstraints {
            $0.top.leading.trailing.equalTo(view.safeAreaLayoutGuide)
            $0.bottom.equalTo(view.keyboardLayoutGuide.snp.top)
        }
        stack.snp.makeConstraints {
            $0.top.equalToSuperview().offset(16)
            $0.bottom.equalToSuperview().inset(16)
            $0.leading.trailing.equalTo(scroll.frameLayoutGuide).inset(20)
        }
        model.$state.sink { [weak self] in self?.render($0) }.store(in: &cancellables)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !field.isFirstResponder { field.becomeFirstResponder() }
    }

    private func render(_ state: SignInState) {
        guard state.path.last == .create else { return }
        submitButton.isEnabled = !state.isLoading
        submitButton.isLoading = state.isLoading
        appleControl?.isEnabled = !state.isLoading
        field.isEnabled = !state.isLoading
        if let error = state.error, error != errorLabel.text {
            UIAccessibility.post(notification: .announcement, argument: error)
        }
        errorLabel.text = state.error
        errorLabel.isHidden = state.error == nil
    }

    private func submit() {
        Task { await model.submit() }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        submit()
        return false
    }
}

// MARK: - Подписи

/// Заголовок шага — Unbounded (заголовок экрана, D18).
@MainActor func screenTitle(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = Typography.display(26)
    label.textColor = Palette.textPrimary
    label.numberOfLines = 0
    label.accessibilityTraits = .header
    return label
}

@MainActor private func subtitle(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = Typography.text(16)
    label.textColor = Palette.textSecondary
    label.numberOfLines = 0
    return label
}

@MainActor private func caption(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = Typography.text(13)
    label.textColor = Palette.textSecondary
    return label
}
