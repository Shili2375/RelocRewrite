import Foundation

public struct TrajectoryProgress: Equatable, Sendable {
  public let currentLocation: TargetLocation
  public let cumulativeTraveledMeters: Double
  public let totalDistanceMeters: Double
  public let progress: Double
  public let lapCount: Int
  public let isReversing: Bool
  public let isPaused: Bool
  public let isCompleted: Bool
}

public struct TrajectoryEngine {
  private let points: [RoutePoint]
  private let cumulative: [Double]
  public let loopMode: RouteLoopMode
  public let totalDistance: Double
  public let targetDistance: Double?
  public let targetLaps: Int?
  public private(set) var speed: Double
  public private(set) var traveled = 0.0
  public private(set) var isPaused = false
  public private(set) var isCompleted = false
  public init(
    points input: [RoutePoint], loopMode: RouteLoopMode, speed: Double,
    targetDistance: Double? = nil, targetLaps: Int? = nil
  ) throws {
    guard input.count >= 2, input.count <= 100_000, input.allSatisfy(\.isValid), speed.isFinite,
      (0.1...100).contains(speed), targetDistance.map({ $0.isFinite && $0 > 0 }) ?? true,
      targetLaps.map({ $0 > 0 }) ?? true
    else { throw CoreError.invalidRoute }
    var clean = [input[0]]
    for p in input.dropFirst() where GeoMath.distance(clean[clean.count - 1], p) > 0.01 {
      clean.append(p)
    }
    guard clean.count > 1 else { throw CoreError.invalidRoute }
    if loopMode == .closed && GeoMath.distance(clean.last!, clean[0]) > 0.01 {
      clean.append(clean[0])
    }
    var c = [0.0]
    for (a, b) in zip(clean, clean.dropFirst()) { c.append(c.last! + GeoMath.distance(a, b)) }
    self.points = clean
    cumulative = c
    self.loopMode = loopMode
    totalDistance = c.last!
    self.speed = speed
    self.targetDistance = targetDistance
    self.targetLaps = targetLaps
  }
  private var cycleLength: Double { loopMode == .roundTrip ? totalDistance * 2 : totalDistance }
  private var stopDistance: Double {
    var stop = loopMode == .once ? totalDistance : Double.infinity
    if let limit = targetDistance { stop = min(stop, limit) }
    if let laps = targetLaps { stop = min(stop, cycleLength * Double(laps)) }
    return stop
  }
  public mutating func setPaused(_ value: Bool) { isPaused = value }
  public mutating func setSpeed(_ value: Double) {
    if value.isFinite { speed = min(100, max(0.1, value)) }
  }
  @discardableResult public mutating func advance(seconds: Double) -> TrajectoryProgress {
    if !isPaused && !isCompleted && seconds.isFinite && seconds > 0 {
      traveled = min(stopDistance, traveled + speed * min(seconds, 3600))
      if traveled >= stopDistance { isCompleted = true }
    }
    return snapshot
  }
  public var snapshot: TrajectoryProgress {
    let remainder = traveled.truncatingRemainder(dividingBy: cycleLength)
    let reverse = loopMode == .roundTrip && remainder >= totalDistance
    let offset: Double
    switch loopMode {
    case .once: offset = min(traveled, totalDistance)
    case .closed: offset = remainder
    case .roundTrip: offset = reverse ? cycleLength - remainder : remainder
    }
    var low = 0
    var high = cumulative.count - 1
    while high - low > 1 {
      let mid = (low + high) / 2
      if cumulative[mid] <= offset { low = mid } else { high = mid }
    }
    let a = points[low]
    let b = points[high]
    let span = cumulative[high] - cumulative[low]
    let p = GeoMath.interpolate(a, b, fraction: (offset - cumulative[low]) / span)
    let heading = reverse ? GeoMath.bearing(b, a) : GeoMath.bearing(a, b)
    let moving = !isPaused && !isCompleted
    let rawLaps = floor(traveled / cycleLength)
    let laps = rawLaps >= Double(Int.max) ? Int.max : Int(rawLaps)
    return TrajectoryProgress(
      currentLocation: .init(
        point: p, courseDegrees: heading, speedMetersPerSecond: moving ? speed : 0),
      cumulativeTraveledMeters: traveled, totalDistanceMeters: totalDistance,
      progress: offset / totalDistance, lapCount: laps, isReversing: reverse, isPaused: isPaused,
      isCompleted: isCompleted)
  }
}

public struct JoystickEngine {
  public private(set) var position: RoutePoint
  public private(set) var heading: Double = 0
  public private(set) var strength: Double = 0
  public private(set) var traveled: Double = 0
  public private(set) var cruiseLocked = false
  private var lastNonzeroStrength = 0.0
  public var canCruise: Bool { lastNonzeroStrength > 0 }
  public private(set) var maxSpeed: Double
  public init(start: RoutePoint, maxSpeed: Double) {
    position = start
    self.maxSpeed = maxSpeed.isFinite ? min(100, max(0.1, maxSpeed)) : 1.4
  }
  // x: east positive; y: north positive. Radial dead zone and normalized magnitude.
  public mutating func setInput(x: Double, y: Double) {
    guard x.isFinite, y.isFinite else { return }
    let r = min(1, hypot(x, y))
    if r < 0.08 {
      if !cruiseLocked { strength = 0 }
      return
    }
    heading = GeoMath.normalizedHeading(atan2(x, y) * 180 / .pi)
    strength = (r - 0.08) / 0.92
    lastNonzeroStrength = strength
  }
  public mutating func setCruise(_ value: Bool) {
    cruiseLocked = value && canCruise
    strength = cruiseLocked ? lastNonzeroStrength : 0
  }
  public mutating func setSpeed(_ value: Double) {
    if value.isFinite { maxSpeed = min(100, max(0.1, value)) }
  }
  public mutating func advance(seconds: Double) -> TargetLocation {
    let dt = seconds.isFinite ? min(max(seconds, 0), 1) : 0
    let speed = maxSpeed * strength
    let d = speed * dt
    if d > 0 {
      position = GeoMath.destination(from: position, distance: d, heading: heading)
      traveled += d
    }
    return TargetLocation(point: position, courseDegrees: heading, speedMetersPerSecond: speed)
  }
}
