import CoreLocation
import Foundation
import MapKit

/// Заведение рядом: спорт-бар из Apple Maps (D44). Координаты пользователя не покидают устройство,
/// кроме самого запроса к Apple Maps.
struct NearbyPlace: Equatable, Identifiable {
    let id: Int
    let name: String
    /// Метры от пользователя.
    let distance: CLLocationDistance
    let mapItem: MKMapItem
}

struct NearbyState: Equatable {
    enum Content: Equatable {
        case locating
        /// Геопозиция запрещена — кнопка «Настройки».
        case denied
        case loaded([NearbyPlace])
        case empty
        case error
    }

    var content: Content = .locating
}

enum NearbyFormatter {
    static let title = "Где посмотреть рядом"
    static let denied = "Разрешите Tribuna геопозицию в Настройках — покажем спорт-бары рядом"
    static let empty = "Рядом не нашлось спорт-баров"
    static let error = "Не удалось найти места. Проверьте интернет и геопозицию"

    /// «350 м», «1,2 км» — по-русски независимо от языка устройства.
    static func distance(_ meters: CLLocationDistance) -> String {
        let formatter = MKDistanceFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.unitStyle = .abbreviated
        formatter.units = .metric
        return formatter.string(fromDistance: meters)
    }
}

/// «Где посмотреть рядом»: приблизительная геопозиция → поиск спорт-баров в Apple Maps, ближние первыми.
@MainActor
final class NearbyViewModel {
    /// Геопозиция; `LocationError.denied` — запрещена.
    typealias Locate = @MainActor () async throws -> CLLocation
    typealias Search = @MainActor (CLLocation) async throws -> [MKMapItem]

    @Published private(set) var state = NearbyState()
    private let locate: Locate
    private let search: Search
    private var isLoading = false

    init(locate: @escaping Locate = LocationProvider.locate, search: @escaping Search = NearbyViewModel.searchBars) {
        self.locate = locate
        self.search = search
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        state.content = .locating
        do {
            let location = try await locate()
            let places = try await search(location).enumerated().map { index, item in
                NearbyPlace(id: index, name: item.name ?? "Без названия",
                            distance: item.placemark.location?.distance(from: location) ?? 0, mapItem: item)
            }
            .sorted { $0.distance < $1.distance }
            state.content = places.isEmpty ? .empty : .loaded(places)
        } catch LocationError.denied {
            state.content = .denied
        } catch {
            state.content = .error
        }
    }

    /// Маршрут пешком в Картах.
    func didSelect(_ place: NearbyPlace) {
        place.mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    /// Apple Maps: бесплатно, без ключа (MapKit); радиус ~3 км вокруг человека.
    static func searchBars(near location: CLLocation) async throws -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = "спорт-бар"
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 6000, longitudinalMeters: 6000)
        return try await MKLocalSearch(request: request).start().mapItems
    }
}

enum LocationError: Error {
    case denied
}

/// Одна приблизительная геопозиция «при использовании» (D44): точность до километра — для поиска баров хватает.
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    /// Держим себя, пока ждём ответа менеджера.
    private var retainSelf: LocationProvider?

    static func locate() async throws -> CLLocation {
        try await LocationProvider().start()
    }

    private func start() async throws -> CLLocation {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            retainSelf = self
            handle(manager.authorizationStatus)
        }
    }

    private func handle(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: finish(.failure(LocationError.denied))
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        retainSelf = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { if continuation != nil { handle(self.manager.authorizationStatus) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { if let location = locations.last { finish(.success(location)) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(.failure(error)) }
    }
}
