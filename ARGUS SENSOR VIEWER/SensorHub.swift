//==============================
//  SensorHub.swift
//==============================

import Foundation
import CoreLocation
import Combine

@MainActor
final class SensorHub: NSObject, ObservableObject {

  @Published var latitude: Double?
  @Published var longitude: Double?
  @Published var headingDeg: Double?

  private let manager = CLLocationManager()

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.headingFilter = 1
    manager.requestWhenInUseAuthorization()
    manager.startUpdatingLocation()
    if CLLocationManager.headingAvailable() {
      manager.startUpdatingHeading()
    }
  }
}

extension SensorHub: CLLocationManagerDelegate {
  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let loc = locations.last else { return }
    latitude = loc.coordinate.latitude
    longitude = loc.coordinate.longitude
  }

  func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    headingDeg = newHeading.trueHeading > 0 ? newHeading.trueHeading : newHeading.magneticHeading
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    print("Location error:", error)
  }
}
