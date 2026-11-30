import Combine
import CoreDomain
import Foundation

/// Фото профиля (D43, D44): файл `<user id>.jpg` в `Application Support/avatars`, только на устройстве.
/// Удаление профиля стирает папку.
@MainActor
final class LocalAvatarStore: AvatarStore {
    private let subject = CurrentValueSubject<Data?, Never>(nil)
    private let directory: URL
    private var userID: String?
    private var subscription: AnyCancellable?

    init(account: Account, directory: URL) {
        self.directory = directory
        subscription = account.statePublisher.sink { [weak self] in self?.apply($0) }
    }

    var image: Data? { subject.value }
    var imagePublisher: AnyPublisher<Data?, Never> { subject.removeDuplicates().eraseToAnyPublisher() }

    func upload(_ jpeg: Data) async throws {
        guard let userID else { throw AccountError.unknown }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try jpeg.write(to: file(userID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            throw AccountError.unknown
        }
        subject.value = jpeg
    }

    func remove() async throws {
        guard let userID else { return }
        try? FileManager.default.removeItem(at: file(userID))
        subject.value = nil
    }

    private func apply(_ state: AccountState) {
        switch state {
        case .unknown:
            break
        case .signedOut:
            userID = nil
            subject.value = nil
            try? FileManager.default.removeItem(at: directory)
        case let .signedIn(user) where user.id != userID:
            userID = user.id
            subject.value = try? Data(contentsOf: file(user.id))
        case .signedIn:
            break
        }
    }

    private func file(_ id: String) -> URL {
        directory.appendingPathComponent((id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id) + ".jpg")
    }
}
