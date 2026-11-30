import Combine
import CoreDomain
import Foundation

/// Подписки пользователя (D31): id подкаста → дата подписки, копия в iCloud KVS (D44).
@MainActor
final class SyncedSubscriptionsStore: SubscriptionsStore {
    static let collectionName = "podcasts.subscriptions"
    let collection: SyncedCollection<Date>
    private let now: () -> Date

    init(defaults: UserDefaults, account: Account, remote: (any UserDataRemote<Date>)?,
         notifications: NotificationCenter = .default, now: @escaping () -> Date = Date.init) {
        self.now = now
        collection = SyncedCollection(name: Self.collectionName, defaults: defaults, account: account, remote: remote,
                                      notifications: notifications, now: now)
    }

    var subscriptions: [String: Date] { collection.value }

    var subscriptionsPublisher: AnyPublisher<[String: Date], Never> { collection.subject.eraseToAnyPublisher() }

    func toggle(_ podcastID: String) {
        collection.set(podcastID, collection.value[podcastID] == nil ? now() : nil)
    }

    func refreshFromServer(force: Bool = false) async { await collection.refresh(force: force) }

    func flush() async { await collection.flush() }
}
