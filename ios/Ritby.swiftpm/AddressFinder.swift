import CoreLocation
import MapKit
import Observation
import UIKit

/// Finds out which address the home has while it is being scanned, so that it stands on the plan when the scan is
/// done. The place itself is only used here on the phone, to ask Apple's maps for the address, and is not sent on.
@Observable
final class AddressFinder: NSObject {
    /// What it thinks the address is.
    private(set) var suggestion: String?
    @ObservationIgnored private(set) var place: CLLocation?

    @ObservationIgnored private let locations = CLLocationManager()
    @ObservationIgnored private var answered: [CheckedContinuation<Void, Never>] = []
    /// A scan is going on.
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var asks: Task<Void, Never>?

    /// Indoors the phone is seldom surer than this of where it is. Beyond it the street may still be right, but
    /// the number would be a guess among the neighbours.
    static let sureOfNumber = 40.0
    static let sureOfStreet = 150.0

    override init() {
        super.init()
        locations.delegate = self
        locations.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// Asks for permission the first time, and waits for the answer, so that the question about the camera does not
    /// come on top of it. Whoever says no writes the address by hand and is not asked again. The scan never depends on
    /// this: a phone that puts no question, as when it may not know any place at all, is not waited for.
    func begin() async {
        (suggestion, place, isWanted) = (nil, nil, ScanParts.address)
        guard isWanted else { return }
        if locations.authorizationStatus == .notDetermined {
            await withCheckedContinuation { answer in
                answered.append(answer)
                locations.requestWhenInUseAuthorization()
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    // While the question is up the app is not the active one.
                    if UIApplication.shared.applicationState == .active { goOn() }
                }
            }
        }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(locations.authorizationStatus) else { return }
        locations.startUpdatingLocation()
    }

    /// The scan is done, and with it the need to know where the phone is.
    func end() {
        isWanted = false
        locations.stopUpdatingLocation()
    }

    private func goOn() {
        answered.forEach { $0.resume() }
        answered = []
    }

    private func heard(_ location: CLLocation) {
        // An old place is from before one went in, and a worse one tells nothing new.
        guard location.horizontalAccuracy > 0, location.horizontalAccuracy <= Self.sureOfStreet,
              location.timestamp.timeIntervalSinceNow > -60,
              location.horizontalAccuracy < (place?.horizontalAccuracy ?? .infinity) * 0.8
        else { return }
        place = location
        asks?.cancel()
        asks = Task {
            // The place gets better in the first seconds. Apple wants to be asked once and not for every step.
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled,
                  let found = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "sv_SE")).first,
                  !Task.isCancelled
            else { return }
            let isSure = location.horizontalAccuracy <= Self.sureOfNumber
            suggestion = AddressParts.found(street: found.thoroughfare, number: isSure ? found.subThoroughfare : nil) ?? suggestion
        }
    }
}

extension AddressFinder: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Core Location calls on the thread that made the manager, which is the main one.
        MainActor.assumeIsolated {
            guard locations.authorizationStatus != .notDetermined else { return }
            goOn()
            // The answer came after the scan had begun.
            if isWanted, [.authorizedWhenInUse, .authorizedAlways].contains(locations.authorizationStatus) { locations.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations found: [CLLocation]) {
        MainActor.assumeIsolated { found.last.map(heard) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Indoors it may take a while. The scan goes on, and the address can always be written.
    }
}

/// Addresses that begin with what has been written, the nearest first.
@Observable
final class AddressSuggestions: NSObject {
    private(set) var found: [String] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    init(near place: CLLocation?) {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
        // The whole country when the phone does not know where it is.
        completer.region = place.map { MKCoordinateRegion(center: $0.coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000) }
            ?? MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 62, longitude: 16), span: MKCoordinateSpan(latitudeDelta: 14, longitudeDelta: 14))
    }

    func look(for text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.count < 3 { found = [] } else { completer.queryFragment = text }
    }
}

extension AddressSuggestions: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            var seen = Set<String>()
            found = self.completer.results.map(\.title).filter { seen.insert($0).inserted }.prefix(4).map { $0 }
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        // Without a network one writes the whole address.
    }
}
