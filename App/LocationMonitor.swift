import CoreLocation
import SwiftUI

final class LocationMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
  @Published private(set) var location: CLLocation?
  @Published private(set) var status = "尚未开始"
  @Published private(set) var monitoring = false
  private let manager = CLLocationManager()
  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
  }
  func start() {
    monitoring = true
    check()
  }
  func stop() {
    monitoring = false
    manager.stopUpdatingLocation()
    status = "已停止实测"
  }
  private func check() {
    guard monitoring else { return }
    switch manager.authorizationStatus {
    case .notDetermined:
      status = "等待定位权限"
      manager.requestWhenInUseAuthorization()
    case .authorizedAlways, .authorizedWhenInUse:
      status = "正在读取系统实际定位"
      manager.startUpdatingLocation()
    case .denied, .restricted:
      status = "定位权限未授权"
      monitoring = false
    @unknown default:
      status = "未知权限"
      monitoring = false
    }
  }
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { check() }
  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    if let latest = locations.last {
      location = latest
      status = "系统定位 · \(latest.timestamp.formatted(.dateTime.hour().minute().second()))"
    }
  }
  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    status = error.localizedDescription
  }
  func source(_ value: Bool?) -> String { value.map { $0 ? "是" : "否" } ?? "系统未提供" }
}
