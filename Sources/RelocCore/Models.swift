import Foundation

public struct RoutePoint: Codable, Equatable, Sendable {
  public var latitude: Double
  public var longitude: Double
  public var altitude: Double
  public init(latitude: Double, longitude: Double, altitude: Double = 0) {
    self.latitude = latitude
    self.longitude = longitude
    self.altitude = altitude
  }
  public var isValid: Bool {
    latitude.isFinite && longitude.isFinite && altitude.isFinite && (-90...90).contains(latitude)
      && (-180...180).contains(longitude) && (-500...50000).contains(altitude)
  }
}

public struct TargetLocation: Codable, Equatable, Sendable {
  public var latitude: Double
  public var longitude: Double
  public var altitude: Double
  public var courseDegrees: Double
  public var speedKnots: Double
  public var point: RoutePoint {
    RoutePoint(latitude: latitude, longitude: longitude, altitude: altitude)
  }
  public var speedMetersPerSecond: Double { speedKnots / 1.94384449244 }
  public init(point: RoutePoint, courseDegrees: Double = 0, speedMetersPerSecond: Double = 0) {
    latitude = point.latitude
    longitude = point.longitude
    altitude = point.altitude
    self.courseDegrees = courseDegrees
    speedKnots = speedMetersPerSecond * 1.94384449244
  }
}

public enum RouteLoopMode: String, Codable, CaseIterable, Identifiable, Sendable {
  case once, roundTrip, closed
  public var id: String { rawValue }
  public var label: String {
    switch self {
    case .once: return "单次定格"
    case .roundTrip: return "折返往返"
    case .closed: return "闭合循环"
    }
  }
}

public enum RouteTransportPreset: String, Codable, CaseIterable, Identifiable, Sendable {
  case walking, running, cycling, driving
  public var id: String { rawValue }
  public var label: String {
    switch self {
    case .walking: return "步行"
    case .running: return "跑步"
    case .cycling: return "骑行"
    case .driving: return "驾车"
    }
  }
  public var defaultSpeed: Double {
    switch self {
    case .walking: return 1.4
    case .running: return 3
    case .cycling: return 5.5
    case .driving: return 13.9
    }
  }
}

public struct SavedRoute: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var points: [RoutePoint]
  public var waypoints: [RoutePoint]
  public var createdAt: Date
  public var isFreehand: Bool
  public var loopMode: RouteLoopMode
  public var preset: RouteTransportPreset
  public var speedMetersPerSecond: Double
  public var targetDistanceMeters: Double?
  public var targetLaps: Int?
  public var totalDistanceMeters: Double { GeoMath.length(points) }
  public init(
    id: UUID = UUID(), name: String, points: [RoutePoint], waypoints: [RoutePoint] = [],
    createdAt: Date = Date(), isFreehand: Bool = false, loopMode: RouteLoopMode = .once,
    preset: RouteTransportPreset = .walking, speedMetersPerSecond: Double = 1.4,
    targetDistanceMeters: Double? = nil, targetLaps: Int? = nil
  ) {
    self.id = id
    self.name = name
    self.points = points
    self.waypoints = waypoints
    self.createdAt = createdAt
    self.isFreehand = isFreehand
    self.loopMode = loopMode
    self.preset = preset
    self.speedMetersPerSecond = speedMetersPerSecond
    self.targetDistanceMeters = targetDistanceMeters
    self.targetLaps = targetLaps
  }
  public var isValid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && points.count >= 2
      && points.count <= 100_000 && points.allSatisfy(\.isValid) && waypoints.allSatisfy(\.isValid)
      && totalDistanceMeters > 0.01 && speedMetersPerSecond.isFinite
      && (0.1...100).contains(speedMetersPerSecond)
      && (targetDistanceMeters.map { $0.isFinite && $0 > 0 } ?? true)
      && (targetLaps.map { $0 > 0 } ?? true)
  }
}

public struct FavoriteLocation: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var latitude: Double
  public var longitude: Double
  public var altitude: Double
  public var group: String?
  public var note: String?
  public var subtitle: String?
  public var point: RoutePoint {
    .init(latitude: latitude, longitude: longitude, altitude: altitude)
  }
  public init(
    id: UUID = UUID(), name: String, point: RoutePoint, group: String? = nil, note: String? = nil,
    subtitle: String? = nil
  ) {
    self.id = id
    self.name = name
    latitude = point.latitude
    longitude = point.longitude
    altitude = point.altitude
    self.group = group
    self.note = note
    self.subtitle = subtitle
  }
}

public struct RelocBackupArchive: Codable, Equatable, Sendable {
  public var schema: String = "reloc-rewrite.backup"
  public var version: Int = 1
  public var exportedAt: Date = Date()
  public var favorites: [FavoriteLocation] = []
  public var savedRoutes: [SavedRoute] = []
  public init(favorites: [FavoriteLocation] = [], savedRoutes: [SavedRoute] = []) {
    self.favorites = favorites
    self.savedRoutes = savedRoutes
  }
  public func validated() throws -> Self {
    guard schema == "reloc-rewrite.backup", version == 1, favorites.count <= 10000,
      savedRoutes.count <= 10000,
      favorites.allSatisfy({ $0.point.isValid && !$0.name.isEmpty }),
      savedRoutes.allSatisfy(\.isValid)
    else { throw CoreError.invalidArchive }
    return self
  }
}

public enum CoreError: LocalizedError, Equatable {
  case invalidRoute, invalidGPX, tooLarge, invalidArchive
  public var errorDescription: String? {
    switch self {
    case .invalidRoute: return "路线无效：至少需要两个不同的合法坐标。"
    case .invalidGPX: return "GPX 文件无效或未包含合法坐标。"
    case .tooLarge: return "文件或坐标数量超过限制。"
    case .invalidArchive: return "备份格式、版本或数据不合法。"
    }
  }
}
