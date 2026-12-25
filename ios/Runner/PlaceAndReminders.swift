import CoreLocation
import UserNotifications

/// One look at where the phone is, and weekly class reminders.
@MainActor
final class PlaceAndReminders: NSObject, CLLocationManagerDelegate {
  typealias Done = (Result<Any?, Error>) -> Void

  private let manager = CLLocationManager()
  private var waiting: Done?
  private var best: CLLocation?
  private var limit: Timer?

  // MARK: Location

  func locate(done: @escaping Done) {
    if waiting != nil { return done(.failure(Notice("Already looking for this phone’s location."))) }
    waiting = done
    best = nil
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
    if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { begin() }
  }

  private func begin() {
    guard waiting != nil, limit == nil else { return }
    let status = manager.authorizationStatus
    guard status == .authorizedWhenInUse || status == .authorizedAlways, manager.accuracyAuthorization == .fullAccuracy else {
      return finish(Notice("Allow precise location for FaceAttend in iPhone settings, then try again."))
    }
    limit = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.finish(nil) }
    }
    manager.startUpdatingLocation()
  }

  private func finish(_ problem: Notice?) {
    manager.stopUpdatingLocation()
    limit?.invalidate()
    limit = nil
    let done = waiting
    waiting = nil
    if let problem = problem { done?(.failure(problem)); return }
    guard let place = best else {
      done?(.failure(Notice("Turn on location, stand near a window and try again.")))
      return
    }
    if #available(iOS 15.0, *), place.sourceInformation?.isSimulatedBySoftware == true {
      done?(.failure(Notice("This phone reports a simulated location. Switch that off first.")))
      return
    }
    done?(.success(["lat": place.coordinate.latitude, "lng": place.coordinate.longitude, "acc": place.horizontalAccuracy]))
  }

  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let asked = manager.authorizationStatus != .notDetermined
    DispatchQueue.main.async { if asked { self.begin() } }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations found: [CLLocation]) {
    // The first reading can be an old one from memory.
    let fresh = found.filter { $0.horizontalAccuracy >= 0 && -$0.timestamp.timeIntervalSinceNow < 15 }
    DispatchQueue.main.async {
      guard self.waiting != nil else { return }
      for place in fresh where place.horizontalAccuracy < self.best?.horizontalAccuracy ?? .infinity { self.best = place }
      if let best = self.best, best.horizontalAccuracy <= 40 { self.finish(nil) }
    }
  }

  // Passing trouble. The time limit ends the search.
  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

  // MARK: Reminders

  static var reminding: Bool { UserDefaults.standard.bool(forKey: "reminding") }

  /// Replaces all reminders. Nil switches them off. Answers false when notifications are not allowed.
  func remind(_ items: [[String: Any]]?, done: @escaping Done) {
    let center = UNUserNotificationCenter.current()
    guard let items = items else {
      center.removeAllPendingNotificationRequests()
      UserDefaults.standard.set(false, forKey: "reminding")
      return done(.success(false))
    }
    let requests = items.enumerated().compactMap { i, item -> UNNotificationRequest? in
      guard let day = item["day"] as? Int, let minute = item["minute"] as? Int else { return nil }
      let content = UNMutableNotificationContent()
      content.title = item["title"] as? String ?? ""
      content.body = item["body"] as? String ?? ""
      content.sound = .default
      let time = DateComponents(hour: minute / 60, minute: minute % 60, weekday: day + 1)
      return UNNotificationRequest(identifier: "class\(i)", content: content,
                                   trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true))
    }
    center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
      DispatchQueue.main.async {
        center.removeAllPendingNotificationRequests()
        if allowed { requests.forEach { center.add($0) } }
        UserDefaults.standard.set(allowed, forKey: "reminding")
        done(.success(allowed))
      }
    }
  }
}
