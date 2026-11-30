import Combine
import CoreUI
import SnapKit
import UIKit

/// Лист «Где посмотреть рядом» (D44): спорт-бары из Apple Maps, ближние первыми; нажатие — маршрут в Картах.
final class NearbyViewController: UITableViewController {
    private let viewModel: NearbyViewModel
    private let openSettings: () -> Void
    private var places: [NearbyPlace] = []
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let actionButton = UIButton(type: .system)
    private var cancellables: Set<AnyCancellable> = []

    init(viewModel: NearbyViewModel, openSettings: @escaping () -> Void) {
        self.viewModel = viewModel
        self.openSettings = openSettings
        super.init(style: .insetGrouped)
        title = NearbyFormatter.title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не используется") }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = Palette.background
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        statusLabel.font = Typography.text(15)
        statusLabel.textColor = Palette.textSecondary
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        spinner.color = Palette.textSecondary
        actionButton.setTitleColor(Palette.accent, for: .normal)
        actionButton.titleLabel?.font = Typography.text(15, .semibold)
        actionButton.addAction(UIAction { [weak self] _ in self?.didTapAction() }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [spinner, statusLabel, actionButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        let background = UIView()
        background.addSubview(stack)
        stack.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.leading.trailing.equalToSuperview().inset(32)
        }
        tableView.backgroundView = background
        viewModel.$state.sink { [weak self] in self?.render($0) }.store(in: &cancellables)
        Task { await viewModel.load() }
    }

    private func render(_ state: NearbyState) {
        var message: String?
        var action: String?
        places = []
        switch state.content {
        case .locating: break
        case .denied: (message, action) = (NearbyFormatter.denied, "Настройки")
        case let .loaded(found): places = found
        case .empty: (message, action) = (NearbyFormatter.empty, "Повторить")
        case .error: (message, action) = (NearbyFormatter.error, "Повторить")
        }
        if state.content == .locating { spinner.startAnimating() } else { spinner.stopAnimating() }
        statusLabel.text = message
        statusLabel.isHidden = message == nil
        actionButton.setTitle(action, for: .normal)
        actionButton.isHidden = action == nil
        tableView.backgroundView?.isHidden = !places.isEmpty
        tableView.reloadData()
    }

    private func didTapAction() {
        if viewModel.state.content == .denied { openSettings() } else { Task { await viewModel.load() } }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { places.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let place = places[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = UIListContentConfiguration.valueCell()
        content.text = place.name
        content.textProperties.font = Typography.text(16, .medium)
        content.textProperties.color = Palette.textPrimary
        content.secondaryText = NearbyFormatter.distance(place.distance)
        content.secondaryTextProperties.font = Typography.text(14)
        content.secondaryTextProperties.color = Palette.textSecondary
        cell.contentConfiguration = content
        cell.backgroundColor = Palette.surface
        cell.accessoryType = .disclosureIndicator
        cell.accessibilityHint = "Маршрут в Картах"
        return cell
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        places.isEmpty ? nil : "По данным Apple Maps"
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        viewModel.didSelect(places[indexPath.row])
    }
}
