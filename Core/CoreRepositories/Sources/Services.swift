import CoreDomain
import Foundation
import PostgREST
import UserNotifications

/// Сборка источников данных для приложения.
public enum Services {
    /// Закладки, подписки и позиция — профиля `account` (D31, D44); закладки и подписки с `cloudSync` копируются
    /// в iCloud KVS, без него — только на устройстве (отладочные моки). Позиция — всегда только на устройстве.
    @MainActor public static func make(supabaseURL: URL, supabaseKey: String, account: Account, cloudSync: Bool,
                                       defaults: UserDefaults = .standard)
        -> (matches: MatchesRepository, standings: StandingsRepository, bookmarks: BookmarksStore, reminders: RemindersStore, stations: StationsRepository,
            podcasts: PodcastsRepository, episodes: EpisodesRepository, subscriptions: SubscriptionsStore, progress: ListeningProgressStore) {
        let postgrest = catalogClient(supabaseURL: supabaseURL, supabaseKey: supabaseKey)
        // НХЛ убран до лицензии: условия NHL запрещают коммерческое использование (D34).
        let football = FootballRepository(client: postgrest)
        // Локальные хранилища до профиля (D31): без входа данных нет, не переносим.
        for key in ["bookmarks.v1", "podcasts.subscriptions.v1", "podcasts.progress.v1"] { defaults.removeObject(forKey: key) }
        return (
            football,
            football,
            SyncedBookmarksStore(defaults: defaults, account: account, remote: cloudSync ? cloudRemote("bookmarks") : nil),
            LocalRemindersStore(center: UNUserNotificationCenter.current()),
            SupabaseStationsRepository(client: postgrest),
            podcastsRepository(postgrest),
            feedRepository(),
            SyncedSubscriptionsStore(defaults: defaults, account: account,
                                     remote: cloudSync ? cloudRemote(SyncedSubscriptionsStore.collectionName) : nil),
            SyncedListeningProgressStore(defaults: defaults, account: account, remote: nil)
        )
    }

    /// Фоновое обновление (D35): ленты подписок последнего вошедшего — в кеш `FeedRepository`,
    /// чтобы новые выпуски были на экране сразу при открытии. Отмена задачи — выходим между лентами.
    /// Возвращает выпуски, вышедшие с прошлого обновления (с флагом 1.2 — для уведомлений «Новые выпуски», D41).
    @discardableResult
    @MainActor public static func refreshSubscribedFeeds(supabaseURL: URL, supabaseKey: String,
                                                         defaults: UserDefaults = .standard) async -> [(podcast: Podcast, episode: Episode)] {
        let subscribed = SyncedCollection<Date>.storedValue(name: SyncedSubscriptionsStore.collectionName, defaults: defaults)
        guard !subscribed.isEmpty,
              let podcasts = try? await podcastsRepository(catalogClient(supabaseURL: supabaseURL, supabaseKey: supabaseKey)).podcasts()
        else { return [] }
        let feeds = feedRepository()
        var newest: [Episode] = []
        for podcast in podcasts where subscribed[podcast.id] != nil {
            guard !Task.isCancelled else { break }
            if let latest = try? await feeds.episodes(for: podcast, forceRefresh: true).first { newest.append(latest) }
        }
        #if FEATURE_PROFILE2
        let saved = defaults.dictionary(forKey: NewEpisodes.lastSeenKey) as? [String: Date] ?? [:]
        let (new, lastSeen) = NewEpisodes.detect(newest: newest, lastSeen: saved)
        defaults.set(lastSeen, forKey: NewEpisodes.lastSeenKey)
        return new.compactMap { episode in podcasts.first { $0.id == episode.podcastID }.map { ($0, episode) } }
        #else
        return []
        #endif
    }

    /// Каталоги — без входа: publishable-ключ идёт заголовком apikey.
    static func catalogClient(supabaseURL: URL, supabaseKey: String) -> PostgrestClient {
        PostgrestClient(
            url: supabaseURL.appendingPathComponent("rest/v1"),
            headers: ["apikey": supabaseKey],
            logger: nil,
            decoder: FootballRepository.decoder
        )
    }

    private static var caches: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }

    private static func podcastsRepository(_ client: PostgrestClient) -> SupabasePodcastsRepository {
        SupabasePodcastsRepository(client: client, cacheFile: caches.appendingPathComponent("podcasts.json"))
    }

    private static func feedRepository() -> FeedRepository {
        FeedRepository(directory: caches.appendingPathComponent("feeds"), fetch: FeedRepository.fetch(session: .shared))
    }

    /// Коллекции профиля, чья копия лежит в iCloud KVS: удаление профиля стирает их и там (D44).
    @MainActor private static let cloudCollections = ["bookmarks", SyncedSubscriptionsStore.collectionName]

    @MainActor private static func cloudRemote(_ name: String) -> CloudUserDataRemote<Date> {
        CloudUserDataRemote(key: CloudUserDataRemote<Date>.key(name), cloud: NSUbiquitousKeyValueStore.default)
    }

    /// Профиль на устройстве и его фото (D44). Звать один раз: ворота, Профиль и хранилища слушают один и тот же аккаунт.
    @MainActor public static func makeAccount() -> (account: Account, avatars: AvatarStore) {
        let account = LocalAccount(storage: KeychainProfileStorage(), cloud: NSUbiquitousKeyValueStore.default,
                                   cloudKeys: cloudCollections.map(CloudUserDataRemote<Date>.key))
        // Копия фото из Supabase Storage (D43) больше не нужна.
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("avatars"))
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return (account, LocalAvatarStore(account: account, directory: support.appendingPathComponent("avatars")))
    }
}
