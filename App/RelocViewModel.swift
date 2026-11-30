import Foundation
import MapKit
import SwiftUI

extension RoutePoint {
  var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
  }
  init(_ coordinate: CLLocationCoordinate2D, altitude: Double = 0) {
    self.init(latitude: coordinate.latitude, longitude: coordinate.longitude, altitude: altitude)
  }
  var display: String { String(format: "%.6f, %.6f", latitude, longitude) }
}

enum SimulationMode: String, CaseIterable, Identifiable {
  case fixed = "定点"
  case route = "轨迹"
  case joystick = "摇杆"
  var id: String { rawValue }
}

struct MapCommand: Equatable {
  var id = UUID()
  var points: [RoutePoint]
}

/// Explicit local output boundary. Production system/location accessory integration is NOT implemented.
protocol LocationSink: AnyObject {
  func begin()
  func publish(_ location: TargetLocation, at date: Date)
  func end()
}

final class PreviewLocationSink: LocationSink {
  private(set) var latest: TargetLocation?
  func begin() { latest = nil }
  func publish(_ location: TargetLocation, at date: Date) { latest = location }
  func end() { latest = nil }
}

@MainActor final class RelocViewModel: ObservableObject {
  @Published var mode: SimulationMode = .fixed
  @Published var selected = RoutePoint(latitude: 35.681236, longitude: 139.767125)
  @Published private(set) var waypoints: [RoutePoint] = []
  @Published private(set) var route: [RoutePoint] = [] {
    didSet {
      baseRouteDistance = GeoMath.length(route)
      closedRoute = route
      closureDistance = 0
      if route.count > 1, let first = route.first, let last = route.last {
        closureDistance = GeoMath.distance(last, first)
        if closureDistance > 0.01 { closedRoute.append(first) } else { closureDistance = 0 }
      }
    }
  }
  private var baseRouteDistance = 0.0
  private var closureDistance = 0.0
  private var closedRoute: [RoutePoint] = []
  @Published private(set) var isFreehand = false
  @Published var drawing = false
  @Published var mapType: MKMapType = .standard
  @Published var mapCommand = MapCommand(points: [
    RoutePoint(latitude: 35.681236, longitude: 139.767125)
  ])
  @Published var preset: RouteTransportPreset = .walking
  @Published var loopMode: RouteLoopMode = .once
  @Published var speed: Double = 1.4 {
    didSet {
      trajectory?.setSpeed(speed)
      joystick?.setSpeed(speed)
    }
  }
  @Published var targetDistanceText = ""
  @Published var targetLapsText = ""
  @Published private(set) var running = false
  @Published private(set) var paused = false
  @Published private(set) var completed = false
  @Published private(set) var cruise = false
  @Published private(set) var sample: TargetLocation?
  @Published private(set) var distance = 0.0
  @Published private(set) var progress = 0.0
  @Published private(set) var laps = 0
  @Published private(set) var planning = false
  @Published private(set) var favorites: [FavoriteLocation] = []
  @Published private(set) var savedRoutes: [SavedRoute] = []
  @Published private(set) var logs: [String] = []
  @Published var error: String?
  private var trajectory: TrajectoryEngine?
  private var joystick: JoystickEngine?
  private var timer: Timer?
  private var lastTick = 0.0
  private var lastLog = Date.distantPast
  private let sink: LocationSink
  private var routeUndo: [([RoutePoint], [RoutePoint], Bool)] = []
  private var planTask: Task<Void, Never>?
  private var planID = UUID()
  private var activeDirections: MKDirections?
  private var storage: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("RelocRewrite", isDirectory: true).appendingPathComponent(
        "library.json")
  }
  init(sink: LocationSink = PreviewLocationSink()) {
    self.sink = sink
    do {
      if FileManager.default.fileExists(atPath: storage.path) {
        let archive = try JSONDecoder().decode(
          RelocBackupArchive.self, from: Data(contentsOf: storage)
        ).validated()
        favorites = archive.favorites
        savedRoutes = archive.savedRoutes
      }
    } catch { self.error = "无法读取本地收藏：\(error.localizedDescription)" }
  }
  var activePoint: RoutePoint { sample?.point ?? selected }
  var visibleRoute: [RoutePoint] { loopMode == .closed ? closedRoute : route }
  var routeDistance: Double { baseRouteDistance + (loopMode == .closed ? closureDistance : 0) }
  var canStart: Bool {
    !running && !planning && !drawing && (mode != .route || routeDistance > 0.01)
  }
  func setMode(_ value: SimulationMode) {
    guard !running else { return }
    if value != .route {
      cancelPlanning()
      drawing = false
    }
    sample = nil
    completed = false
    mode = value
  }
  func choosePreset(_ value: RouteTransportPreset) {
    preset = value
    speed = value.defaultSpeed
  }
  func select(_ point: RoutePoint, center: Bool = false, addToRoute: Bool = true) {
    guard point.isValid, !running, !planning else { return }
    sample = nil
    completed = false
    selected = point
    if mode == .route && addToRoute {
      if let last = waypoints.last, GeoMath.distance(last, point) < 0.05 { return }
      guard waypoints.count < 1000 else {
        error = "最多支持 1000 个手动途经点。"
        return
      }
      rememberRoute()
      waypoints.append(point)
      route.append(point)
      isFreehand = false
    }
    if center { mapCommand = MapCommand(points: [point]) }
  }
  func focus() { mapCommand = MapCommand(points: [activePoint]) }
  func fitRoute() { if !visibleRoute.isEmpty { mapCommand = MapCommand(points: visibleRoute) } }
  private func rememberRoute() {
    routeUndo.append((waypoints, route, isFreehand))
    if routeUndo.count > 20 { routeUndo.removeFirst() }
  }
  func undo() {
    guard !running, !planning, let last = routeUndo.popLast() else { return }
    waypoints = last.0
    route = last.1
    isFreehand = last.2
    sample = nil
    completed = false
  }
  func clearRoute() {
    guard !running else { return }
    cancelPlanning()
    rememberRoute()
    waypoints = []
    route = []
    isFreehand = false
    drawing = false
    sample = nil
    completed = false
  }
  func reverseRoute() {
    guard !running, !planning else { return }
    rememberRoute()
    waypoints.reverse()
    route.reverse()
    sample = nil
    completed = false
  }
  func applyStroke(_ points: [RoutePoint]) {
    drawing = false
    guard !running, !planning, points.count >= 2, points.allSatisfy(\.isValid) else { return }
    let simplified = GeoMath.simplify(points, tolerance: 2)
    guard GeoMath.length(simplified) > 0.01 else { return }
    rememberRoute()
    waypoints = [simplified.first!, simplified.last!]
    route = simplified
    isFreehand = true
    selected = simplified[0]
    sample = nil
    completed = false
  }
  func cancelPlanning() {
    planID = UUID()
    planTask?.cancel()
    activeDirections?.cancel()
    planTask = nil
    activeDirections = nil
    planning = false
  }
  func planRoad() {
    guard !running, !planning, !drawing, waypoints.count >= 2 else { return }
    guard waypoints.count <= 12 else {
      error = "道路规划最多支持 12 个途经点。"
      return
    }
    guard preset != .cycling else {
      error = "本版本未实现骑行道路规划；请使用手绘或导入 GPX。"
      return
    }
    let input = waypoints
    let transport: MKDirectionsTransportType = preset == .driving ? .automobile : .walking
    let id = UUID()
    planID = id
    planning = true
    planTask = Task { [weak self] in
      guard let self else { return }
      defer {
        if self.planID == id {
          self.planning = false
          self.activeDirections = nil
          self.planTask = nil
        }
      }
      do {
        var result = [RoutePoint]()
        for (a, b) in zip(input, input.dropFirst()) {
          try Task.checkCancellation()
          let req = MKDirections.Request()
          req.source = MKMapItem(placemark: MKPlacemark(coordinate: a.coordinate))
          req.destination = MKMapItem(placemark: MKPlacemark(coordinate: b.coordinate))
          req.transportType = transport
          let directions = MKDirections(request: req)
          self.activeDirections = directions
          let response = try await directions.calculate()
          try Task.checkCancellation()
          guard self.planID == id else { return }
          guard let polyline = response.routes.first?.polyline, polyline.pointCount >= 2 else {
            throw CoreError.invalidRoute
          }
          var coords = Array(repeating: kCLLocationCoordinate2DInvalid, count: polyline.pointCount)
          polyline.getCoordinates(&coords, range: NSRange(location: 0, length: coords.count))
          let leg = coords.map { RoutePoint($0) }
          guard leg.allSatisfy(\.isValid) else { throw CoreError.invalidRoute }
          result.append(contentsOf: result.isEmpty ? leg : Array(leg.dropFirst()))
          guard result.count <= 100_000 else { throw CoreError.tooLarge }
        }
        guard self.planID == id else { return }
        self.rememberRoute()
        self.route = result
        self.isFreehand = false
        self.sample = nil
        self.completed = false
        self.fitRoute()
      } catch {
        if !Task.isCancelled && self.planID == id {
          self.error = "道路规划失败：\(error.localizedDescription)"
        }
      }
    }
  }
  private func parsedLimits() throws -> (Double?, Int?) {
    let d = targetDistanceText.trimmingCharacters(in: .whitespacesAndNewlines)
    let l = targetLapsText.trimmingCharacters(in: .whitespacesAndNewlines)
    let distance = Double(d)
    let laps = Int(l)
    guard d.isEmpty || (distance.map { $0.isFinite && $0 > 0 && $0 <= 100_000 } ?? false),
      l.isEmpty || (laps.map { (1...10000).contains($0) } ?? false)
    else {
      throw NSError(
        domain: "Reloc", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "请输入有效目标距离（0–100000 km，不含 0）或圈数（1–10000）。"])
    }
    return (distance.map { $0 * 1000 }, laps)
  }
  func start() {
    guard canStart else { return }
    do {
      trajectory = nil
      joystick = nil
      paused = false
      completed = false
      cruise = false
      distance = 0
      progress = 0
      laps = 0
      switch mode {
      case .fixed: sample = TargetLocation(point: selected)
      case .route:
        let limits = try parsedLimits()
        let engine = try TrajectoryEngine(
          points: route, loopMode: loopMode, speed: speed, targetDistance: limits.0,
          targetLaps: limits.1)
        trajectory = engine
        sample = engine.snapshot.currentLocation
      case .joystick:
        joystick = JoystickEngine(start: selected, maxSpeed: speed)
        sample = TargetLocation(point: selected)
      }
      sink.begin()
      running = true
      lastTick = ProcessInfo.processInfo.systemUptime
      lastLog = .distantPast
      appendLog("开始\(mode.rawValue)预览（仅 App 内）")
      if let sample { sink.publish(sample, at: Date()) }
      timer?.invalidate()
      let newTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.tick() }
      }
      RunLoop.main.add(newTimer, forMode: .common)
      timer = newTimer
    } catch { self.error = error.localizedDescription }
  }
  private func tick() {
    guard running else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = min(1, max(0, now - lastTick))
    lastTick = now
    var ended = false
    if var e = trajectory {
      let p = e.advance(seconds: elapsed)
      trajectory = e
      sample = p.currentLocation
      distance = p.cumulativeTraveledMeters
      progress = p.progress
      laps = p.lapCount
      ended = p.isCompleted
    }
    if var j = joystick {
      sample = j.advance(seconds: elapsed)
      distance = j.traveled
      joystick = j
    }
    if let sample {
      let time = Date()
      sink.publish(sample, at: time)
      if time.timeIntervalSince(lastLog) >= 1 {
        lastLog = time
        for line in NMEAGenerator.locationSentences(sample, at: time) {
          appendLog(line.trimmingCharacters(in: .whitespacesAndNewlines))
        }
      }
    }
    if ended {
      completed = true
      endSession(clearSample: false)
      appendLog("轨迹已达到终点或目标")
    }
  }
  private func endSession(clearSample: Bool) {
    timer?.invalidate()
    timer = nil
    running = false
    paused = false
    cruise = false
    trajectory = nil
    joystick = nil
    sink.end()
    if clearSample {
      sample = nil
      completed = false
    }
  }
  func stop() {
    if running || sample != nil {
      endSession(clearSample: true)
      appendLog("已停止本地预览")
    }
  }
  func background() {
    if running {
      stop()
      appendLog("进入后台：已停止预览")
    }
    cancelPlanning()
  }
  func togglePause() {
    guard running, mode == .route else { return }
    paused.toggle()
    trajectory?.setPaused(paused)
    appendLog(paused ? "轨迹暂停" : "轨迹继续")
  }
  func joystickInput(x: Double, y: Double) {
    guard running, mode == .joystick else { return }
    joystick?.setInput(x: x, y: y)
  }
  func toggleCruise() {
    guard running, mode == .joystick else { return }
    if !cruise && joystick?.canCruise != true {
      error = "请先推动摇杆，再锁定巡航。"
      return
    }
    cruise.toggle()
    joystick?.setCruise(cruise)
  }
  func clearLogs() { logs = [] }
  private func appendLog(_ text: String) {
    logs.append("\(Date().formatted(.dateTime.hour().minute().second()))  \(text)")
    if logs.count > 160 { logs.removeFirst(logs.count - 160) }
  }
  func saveFavorite(name: String) {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !n.isEmpty else {
      error = "请输入名称。"
      return
    }
    favorites.append(FavoriteLocation(name: n, point: activePoint))
    persist()
  }
  func saveRoute(name: String) {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      let l = try parsedLimits()
      let item = SavedRoute(
        name: n, points: route, waypoints: waypoints, isFreehand: isFreehand, loopMode: loopMode,
        preset: preset, speedMetersPerSecond: speed, targetDistanceMeters: l.0, targetLaps: l.1)
      guard item.isValid else { throw CoreError.invalidRoute }
      savedRoutes.append(item)
      persist()
    } catch { self.error = error.localizedDescription }
  }
  func loadFavorite(_ favorite: FavoriteLocation) {
    guard !running else { return }
    setMode(.fixed)
    select(favorite.point, center: true, addToRoute: false)
  }
  func loadRoute(_ item: SavedRoute) {
    guard !running, item.isValid else { return }
    cancelPlanning()
    rememberRoute()
    setMode(.route)
    route = item.points
    waypoints = item.waypoints.isEmpty ? [item.points.first!, item.points.last!] : item.waypoints
    isFreehand = item.isFreehand
    loopMode = item.loopMode
    preset = item.preset
    speed = item.speedMetersPerSecond
    targetDistanceText = item.targetDistanceMeters.map { String($0 / 1000) } ?? ""
    targetLapsText = item.targetLaps.map { String($0) } ?? ""
    selected = route[0]
    fitRoute()
  }
  func deleteFavorites(_ ids: Set<UUID>) {
    favorites.removeAll { ids.contains($0.id) }
    persist()
  }
  func deleteRoutes(_ ids: Set<UUID>) {
    savedRoutes.removeAll { ids.contains($0.id) }
    persist()
  }
  private func persist() {
    do {
      try FileManager.default.createDirectory(
        at: storage.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(RelocBackupArchive(favorites: favorites, savedRoutes: savedRoutes))
        .write(to: storage, options: .atomic)
    } catch { self.error = "保存失败：\(error.localizedDescription)" }
  }
  func exportArchive() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(RelocBackupArchive(favorites: favorites, savedRoutes: savedRoutes))
  }
  func importFile(_ url: URL) {
    guard !running else {
      error = "请先停止预览。"
      return
    }
    let granted = url.startAccessingSecurityScopedResource()
    defer { if granted { url.stopAccessingSecurityScopedResource() } }
    do {
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard size <= GPXCodec.maxBytes else { throw CoreError.tooLarge }
      let data = try Data(contentsOf: url)
      guard data.count <= GPXCodec.maxBytes else { throw CoreError.tooLarge }
      if url.pathExtension.lowercased() == "json" {
        let archive = try JSONDecoder().decode(RelocBackupArchive.self, from: data).validated()
        for f in archive.favorites {
          if let i = favorites.firstIndex(where: { $0.id == f.id }) {
            favorites[i] = f
          } else {
            favorites.append(f)
          }
        }
        for r in archive.savedRoutes {
          if let i = savedRoutes.firstIndex(where: { $0.id == r.id }) {
            savedRoutes[i] = r
          } else {
            savedRoutes.append(r)
          }
        }
        persist()
        appendLog("已导入本项目 JSON 备份")
      } else {
        let gpx = try GPXCodec.parse(data)
        let points = gpx.preferredRoute
        cancelPlanning()
        if points.count == 1 {
          setMode(.fixed)
          select(points[0], center: true, addToRoute: false)
        } else {
          setMode(.route)
          rememberRoute()
          route = points
          waypoints = [points.first!, points.last!]
          isFreehand = true
          selected = points[0]
          fitRoute()
        }
        appendLog("已导入 GPX：\(points.count) 点（多段选择最长点数段）")
      }
    } catch { self.error = "导入失败：\(error.localizedDescription)" }
  }
  func exportGPX(xcode: Bool) throws -> Data {
    try GPXCodec.export(
      points: mode == .route && !visibleRoute.isEmpty ? visibleRoute : [activePoint],
      name: "Reloc route", xcodeWaypoints: xcode, speed: speed)
  }
}
