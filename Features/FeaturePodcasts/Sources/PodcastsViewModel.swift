import Combine
import CoreDomain
import Foundation

/// Вкладка «Подкасты»: «Подборка» (каталог), «Подписки» (плитки и «Новые выпуски») и «Загрузки».
@MainActor
final class PodcastsViewModel {
    @Published private(set) var state: PodcastsState

    /// Текущая загрузка каталога и лент; тесты ждут её `value`.
    private(set) var loadTask: Task<Void, Never>?
    /// Лента только что подписанного подкаста; тесты ждут её `value`.
    private(set) var feedTask: Task<Void, Never>?

    private let repository: PodcastsRepository
    private let episodesRepository: EpisodesRepository
    private let subscriptionsStore: SubscriptionsStore
    private let progressStore: ListeningProgressStore
    private let player: AudioPlayer
    private let downloads: EpisodeDownloads
    private let account: Account
    private let requireSignIn: (SignInReason, @escaping @MainActor () -> Void) -> Void
    private let onOpenPodcast: (Podcast) -> Void
    private let onOpenPlayer: () -> Void
    private let now: () -> Date
    private let calendar: Calendar

    /// nil — каталог ещё не загружен.
    private var catalog: [Podcast]?
    private var catalogFailed = false
    private var episodes: [String: [Episode]] = [:]
    /// Ленты, которые не загрузились и кеша нет.
    private var failedFeeds: Set<String> = []
    private var subscriptions: [String: Date]
    private var progress: [EpisodeID: ListeningProgress]
    private var playback: PlaybackState
    private var downloadItems: [DownloadedEpisode]
    private var hasAppeared = false
    private var accountState: AccountState
    /// Сегмент выбрали руками — по умолчанию больше не пересчитываем.
    private var segmentChosen = false
    private var cancellables = Set<AnyCancellable>()

    init(
        podcasts: PodcastsRepository,
        episodes: EpisodesRepository,
        subscriptions: SubscriptionsStore,
        progress: ListeningProgressStore,
        player: AudioPlayer,
        downloads: EpisodeDownloads,
        account: Account,
        onOpenPodcast: @escaping (Podcast) -> Void,
        onOpenPlayer: @escaping () -> Void,
        requireSignIn: @escaping (SignInReason, @escaping @MainActor () -> Void) -> Void,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        repository = podcasts
        episodesRepository = episodes
        subscriptionsStore = subscriptions
        progressStore = progress
        self.player = player
        self.downloads = downloads
        self.account = account
        self.requireSignIn = requireSignIn
        self.onOpenPodcast = onOpenPodcast
        self.onOpenPlayer = onOpenPlayer
        self.now = now
        self.calendar = calendar
        self.subscriptions = subscriptions.subscriptions
        self.progress = progress.progress
        playback = player.state
        downloadItems = downloads.items
        accountState = account.state
        state = PodcastsState(
            segment: Self.defaultSegment(account.state, subscriptions: subscriptions.subscriptions), badge: nil, content: .status(.loading)
        )

        account.statePublisher.dropFirst().sink { [weak self] value in
            MainActor.assumeIsolated { self?.accountChanged(value) }
        }.store(in: &cancellables)

        subscriptions.subscriptionsPublisher.dropFirst().sink { [weak self] value in
            MainActor.assumeIsolated { self?.subscriptionsChanged(value) }
        }.store(in: &cancellables)
        progress.progressPublisher.dropFirst().sink { [weak self] value in
            MainActor.assumeIsolated {
                self?.progress = value
                self?.render()
            }
        }.store(in: &cancellables)
        player.statePublisher.sink { [weak self] value in
            MainActor.assumeIsolated { self?.playerChanged(value) }
        }.store(in: &cancellables)
        // Прогресс приходит не чаще 2 раз в секунду; экран перенастраивает только изменившиеся строки.
        downloads.itemsPublisher.dropFirst().sink { [weak self] value in
            MainActor.assumeIsolated {
                self?.downloadItems = value
                self?.render()
            }
        }.store(in: &cancellables)
    }

    /// Каждый показ обновляет ленты (репозиторий сам не качает их чаще раза в 30 мин); каталог — только если его нет.
    func viewDidAppear() {
        let isFirst = !hasAppeared
        hasAppeared = true
        load(catalog: isFirst || catalog == nil, force: false)
    }

    func didEnterForeground() {
        guard hasAppeared else { return }
        load(catalog: true, force: false)
    }

    func didPullToRefresh() {
        state.isRefreshing = true
        load(catalog: true, force: true)
    }

    func didTapRetry() {
        catalogFailed = false
        failedFeeds = []
        render()
        load(catalog: catalog == nil, force: false)
    }

    func didSelectSegment(_ segment: PodcastsState.Segment) {
        segmentChosen = true
        state.segment = segment
        render()
    }

    /// «Войти» в приглашении «Подписок» / «Загрузок»; после входа экран перерисует `statePublisher`.
    func didTapSignIn() {
        requireSignIn(state.segment == .downloads ? .download : .subscription) {}
    }

    func didTapPodcast(_ id: String) {
        if let podcast = catalog?.first(where: { $0.id == id }) { onOpenPodcast(podcast) }
    }

    /// Ворота (D31): без входа — лист входа, подписка — после входа; пришедшую за это время с сервера не снимаем.
    func didTapSubscribe(_ id: String) {
        let wasOn = subscriptions[id] != nil
        requireSignIn(.subscription) { [weak self] in
            guard let self, (subscriptionsStore.subscriptions[id] != nil) == wasOn else { return }
            subscriptionsStore.toggle(id)
        }
    }

    /// Кнопка строки: выпуск в плеере — пауза/продолжение, другой — запуск.
    func didTapEpisodeButton(_ id: EpisodeID) {
        guard let (episode, podcast) = entry(id) else { return }
        player.playOrToggle(episode, podcast: podcast)
    }

    /// Строка: выпуск в плеере — открыть плеер, другой — запуск.
    func didTapEpisode(_ id: EpisodeID) {
        guard let (episode, podcast) = entry(id) else { return }
        if playback.item?.episode?.id == id { onOpenPlayer() } else { player.play(.episode(episode, podcast: podcast)) }
    }

    /// Пилюля «Скачать» и меню долгого нажатия: «Скачать» (нет записи или `.failed`), иначе отменить или удалить.
    /// `shown` — действие, которое видел пользователь (меню долгого нажатия); состояние уже другое — нажатие не в счёт.
    /// Ворота (D31): без входа — лист входа, действие — после входа, если состояние загрузки не сменилось.
    func didTapDownloadAction(_ id: EpisodeID, shown: EpisodeRow.DownloadAction? = nil) {
        let shown = shown ?? downloads.action(id)
        requireSignIn(.download) { [weak self] in
            guard let self else { return }
            downloads.perform(id, entry: entry(id), shown: shown)
        }
    }

    /// «Удалить» свайпом в «Загрузках».
    func didSwipeDelete(_ id: EpisodeID) {
        downloads.remove(id)
    }

    // MARK: - Загрузка

    private func load(catalog reloadCatalog: Bool, force: Bool) {
        guard loadTask == nil else { return }
        loadTask = Task { [weak self] in
            guard let self else { return }
            if reloadCatalog {
                do {
                    catalog = try await repository.podcasts()
                    catalogFailed = false
                } catch {
                    // Тихое обновление не затирает уже показанный каталог.
                    if catalog == nil { catalogFailed = true }
                }
                render()
            }
            await loadFeeds(subscribedPodcasts, force: force)
            state.isRefreshing = false
            loadTask = nil
        }
    }

    /// При сбое без кеша репозиторий бросает ошибку; при сбое с кешем отдаёт кеш молча (D27) — показываем его.
    private func loadFeeds(_ podcasts: [Podcast], force: Bool) async {
        guard !podcasts.isEmpty else { return }
        let repository = episodesRepository
        await withTaskGroup(of: (String, [Episode]?).self) { group in
            for podcast in podcasts {
                group.addTask { (podcast.id, try? await repository.episodes(for: podcast, forceRefresh: force)) }
            }
            for await (id, list) in group {
                if let list {
                    episodes[id] = list
                    failedFeeds.remove(id)
                } else if episodes[id] == nil {
                    failedFeeds.insert(id)
                }
                render()
            }
        }
    }

    private func subscriptionsChanged(_ value: [String: Date]) {
        let added = Set(value.keys).subtracting(subscriptions.keys)
        subscriptions = value
        render()
        // Только что подписались — грузим ленту этого подкаста; остальное пересчитываем без запросов.
        let missing = (catalog ?? []).filter { added.contains($0.id) && episodes[$0.id] == nil }
        guard !missing.isEmpty else { return }
        feedTask = Task { [weak self] in await self?.loadFeeds(missing, force: false) }
    }

    /// Сессия прочиталась при запуске, а сегмент ещё не трогали — выбираем по умолчанию заново.
    private func accountChanged(_ value: AccountState) {
        let wasUnknown = accountState == .unknown
        accountState = value
        if wasUnknown, !segmentChosen { state.segment = Self.defaultSegment(value, subscriptions: subscriptions) }
        render()
    }

    private var isSignedIn: Bool {
        if case .signedIn = accountState { true } else { false }
    }

    /// «Подписки», если вошёл и подписки есть, иначе «Подборка»; `unknown` — как без входа.
    private static func defaultSegment(_ account: AccountState, subscriptions: [String: Date]) -> PodcastsState.Segment {
        if case .signedIn = account, !subscriptions.isEmpty { return .subscriptions }
        return .catalog
    }

    private func playerChanged(_ value: PlaybackState) {
        // Позиция меняется дважды в секунду — перерисовываем только при смене выпуска или статуса.
        let changed = value.item != playback.item || value.status != playback.status
        playback = value
        if changed { render() }
    }

    private var subscribedPodcasts: [Podcast] {
        PodcastsFormatter.subscribed(catalog ?? [], subscriptions: subscriptions).map(\.podcast)
    }

    /// Из лент каталога, иначе из снимка загрузки — «Загрузки» работают без каталога.
    private func entry(_ id: EpisodeID) -> (Episode, Podcast)? {
        for podcast in catalog ?? [] {
            if let episode = episodes[podcast.id]?.first(where: { $0.id == id }) { return (episode, podcast) }
        }
        return downloadItems.first { $0.id == id }.map { ($0.episode, $0.podcast) }
    }

    // MARK: - Состояние

    private func render() {
        if !isSignedIn, state.segment != .catalog {
            state.badge = nil
            state.content = .signIn(title: state.segment == .downloads ? "Создайте профиль, чтобы скачивать" : "Создайте профиль, чтобы подписываться")
            return
        }
        if state.segment == .downloads {
            // Бейдж без каталога не посчитать — оставляем прежний.
            if let catalog { state.badge = badge(catalog) }
            state.content = .downloads(downloadsContent())
            return
        }
        guard let catalog else {
            state.badge = nil
            state.content = .status(catalogFailed
                ? StatusMessage(message: "Не удалось загрузить подкасты", showsRetry: true)
                : .loading)
            return
        }
        let subscribed = PodcastsFormatter.subscribed(catalog, subscriptions: subscriptions)
        let feed = PodcastsFormatter.feed(subscribed, episodes: episodes, progress: progress)
        state.badge = badge(catalog)

        switch state.segment {
        case .catalog:
            state.content = .catalog(catalog.map {
                PodcastRow(id: $0.id, title: $0.title, author: $0.author, artworkURL: $0.artworkURL, isSubscribed: subscriptions[$0.id] != nil)
            })
        case .downloads:
            break
        case .subscriptions:
            let tiles = PodcastsFormatter.tiles(subscribed, episodes: episodes, failed: failedFeeds, progress: progress)
            state.content = .subscriptions(tiles: tiles, episodes: episodesContent(subscribed: subscribed, feed: feed))
        }
    }

    private func badge(_ catalog: [Podcast]) -> Int? {
        let subscribed = PodcastsFormatter.subscribed(catalog, subscriptions: subscriptions)
        let count = PodcastsFormatter.feed(subscribed, episodes: episodes, progress: progress).filter(\.isNew).count
        return count > 0 ? count : nil
    }

    /// Скачанные и идущие загрузки из снимков, новые первыми; без «● Новый».
    private func downloadsContent() -> PodcastsState.EpisodesContent {
        guard !downloadItems.isEmpty else { return .status(StatusMessage(message: "Скачанных выпусков нет", showsRetry: false)) }
        let now = now()
        return .rows(downloadItems.enumerated().map { index, item in
            PodcastsFormatter.row(
                item.episode, podcast: item.podcast, isNew: false, isFirst: index == 0, progress: progress, playback: playback,
                download: item, wifiOnly: downloads.wifiOnly, inDownloads: true, now: now, calendar: calendar
            )
        })
    }

    private func episodesContent(
        subscribed: [(podcast: Podcast, since: Date)],
        feed: [(episode: Episode, podcast: Podcast, isNew: Bool)]
    ) -> PodcastsState.EpisodesContent {
        if subscribed.isEmpty {
            return .status(StatusMessage(message: "Подпишитесь на подкасты в «Подборке»", showsRetry: false))
        }
        if !feed.isEmpty {
            let now = now()
            return .rows(feed.enumerated().map { index, item in
                PodcastsFormatter.row(
                    item.episode, podcast: item.podcast, isNew: item.isNew, isFirst: index == 0, progress: progress, playback: playback,
                    download: downloadItems.first { $0.id == item.episode.id }, wifiOnly: downloads.wifiOnly, now: now, calendar: calendar
                )
            })
        }
        let ids = subscribed.map(\.podcast.id)
        if ids.contains(where: { episodes[$0] == nil && !failedFeeds.contains($0) }) { return .status(.loading) }
        if ids.allSatisfy(failedFeeds.contains) {
            return .status(StatusMessage(message: "Не удалось загрузить выпуски", showsRetry: true))
        }
        return .status(StatusMessage(message: "Новых выпусков нет", showsRetry: false))
    }
}

extension AudioPlayer {
    /// Выпуск в плеере — пауза/продолжение, другой — запуск.
    func playOrToggle(_ episode: Episode, podcast: Podcast) {
        if state.item?.episode?.id == episode.id { togglePlayPause() } else { play(.episode(episode, podcast: podcast)) }
    }
}

extension EpisodeDownloads {
    /// Что сделает нажатие сейчас: «Скачать» (нет записи или `.failed`), «Отменить» или «Удалить».
    func action(_ id: EpisodeID) -> EpisodeRow.DownloadAction {
        switch item(id)?.state {
        case nil, .failed: .download
        case .waiting, .downloading: .cancel
        case .downloaded: .remove
        }
    }

    /// «Скачать», если записи нет или она `.failed`; иначе отменить или удалить (`remove` делает и то, и другое).
    /// `shown` не nil и не совпадает с текущим состоянием — ничего не делаем: иначе «Отменить» после конца загрузки удалила бы файл.
    func perform(_ id: EpisodeID, entry: (Episode, Podcast)?, shown: EpisodeRow.DownloadAction? = nil) {
        if let shown, shown != action(id) { return }
        switch item(id)?.state {
        case nil, .failed:
            if let (episode, podcast) = entry { download(episode, podcast: podcast) }
        default:
            remove(id)
        }
    }
}
