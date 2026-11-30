import CoreLocation
import MapKit
import Testing
@testable import FeatureMatch

/// «Где посмотреть рядом» (D44): ближние первыми, запрет геопозиции, пусто, ошибка.
@MainActor
struct NearbyTests {
    let here = CLLocation(latitude: 55.7558, longitude: 37.6173)

    func bar(_ name: String, north meters: Double) -> MKMapItem {
        let coordinate = CLLocationCoordinate2D(latitude: here.coordinate.latitude + meters / 111_000, longitude: here.coordinate.longitude)
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }

    @Test func nearestFirst() async {
        let far = bar("Далеко", north: 2000), near = bar("Близко", north: 300)
        let viewModel = NearbyViewModel(locate: { [here] in here }, search: { _ in [far, near] })
        await viewModel.load()
        guard case let .loaded(places) = viewModel.state.content else { Issue.record("нет списка"); return }
        #expect(places.map(\.name) == ["Близко", "Далеко"])
        #expect(abs(places[0].distance - 300) < 5)
    }

    @Test func deniedEmptyAndError() async {
        struct Down: Error {}
        let denied = NearbyViewModel(locate: { throw LocationError.denied }, search: { _ in [] })
        await denied.load()
        #expect(denied.state.content == .denied)
        let empty = NearbyViewModel(locate: { [here] in here }, search: { _ in [] })
        await empty.load()
        #expect(empty.state.content == .empty)
        let failing = NearbyViewModel(locate: { [here] in here }, search: { _ in throw Down() })
        await failing.load()
        #expect(failing.state.content == .error)
    }

    @Test func distanceInRussian() {
        #expect(NearbyFormatter.distance(350) == "350 м")
        #expect(NearbyFormatter.distance(1200).hasSuffix("км"))
    }
}
