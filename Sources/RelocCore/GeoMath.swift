import Foundation

public enum GeoMath {
  public static let radius = 6_371_008.8
  static func rad(_ d: Double) -> Double { d * .pi / 180 }
  static func deg(_ r: Double) -> Double { r * 180 / .pi }
  public static func normalizedLongitude(_ x: Double) -> Double {
    ((x + 180).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
      - 180
  }
  public static func normalizedHeading(_ x: Double) -> Double {
    (x.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
  }
  public static func distance(_ a: RoutePoint, _ b: RoutePoint) -> Double {
    let p = rad(a.latitude)
    let q = rad(b.latitude)
    let dp = q - p
    let dl = rad(normalizedLongitude(b.longitude - a.longitude))
    let h = pow(sin(dp / 2), 2) + cos(p) * cos(q) * pow(sin(dl / 2), 2)
    return 2 * radius * asin(sqrt(max(0, min(1, h))))
  }
  public static func length(_ points: [RoutePoint]) -> Double {
    zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
  }
  public static func bearing(_ a: RoutePoint, _ b: RoutePoint) -> Double {
    let p = rad(a.latitude)
    let q = rad(b.latitude)
    let d = rad(normalizedLongitude(b.longitude - a.longitude))
    return normalizedHeading(
      deg(atan2(sin(d) * cos(q), cos(p) * sin(q) - sin(p) * cos(q) * cos(d))))
  }
  public static func destination(from p: RoutePoint, distance meters: Double, heading: Double)
    -> RoutePoint
  {
    let a = meters / radius
    let t = rad(heading)
    let phi = rad(p.latitude)
    let lambda = rad(p.longitude)
    let phi2 = asin(max(-1, min(1, sin(phi) * cos(a) + cos(phi) * sin(a) * cos(t))))
    let lambda2 = lambda + atan2(sin(t) * sin(a) * cos(phi), cos(a) - sin(phi) * sin(phi2))
    return RoutePoint(
      latitude: deg(phi2), longitude: normalizedLongitude(deg(lambda2)), altitude: p.altitude)
  }
  public static func interpolate(_ a: RoutePoint, _ b: RoutePoint, fraction: Double) -> RoutePoint {
    let f = max(0, min(1, fraction))
    if f == 0 { return a }
    if f == 1 { return b }
    var p = destination(from: a, distance: distance(a, b) * f, heading: bearing(a, b))
    p.altitude = a.altitude + (b.altitude - a.altitude) * f
    return p
  }
  // Iterative Ramer-Douglas-Peucker; local tangent plane approximation for short map strokes.
  public static func simplify(_ points: [RoutePoint], tolerance: Double) -> [RoutePoint] {
    guard points.count > 2, tolerance > 0, tolerance.isFinite else { return points }
    var keep = Set([0, points.count - 1])
    var stack = [(0, points.count - 1)]
    func error(_ p: RoutePoint, _ a: RoutePoint, _ b: RoutePoint) -> Double {
      let scale = cos(rad(a.latitude))
      let x = rad(normalizedLongitude(p.longitude - a.longitude)) * radius * scale
      let y = rad(p.latitude - a.latitude) * radius
      let u = rad(normalizedLongitude(b.longitude - a.longitude)) * radius * scale
      let v = rad(b.latitude - a.latitude) * radius
      let n = u * u + v * v
      let t = n > 0 ? max(0, min(1, (x * u + y * v) / n)) : 0
      return hypot(x - t * u, y - t * v)
    }
    while let (l, r) = stack.popLast() {
      guard r - l > 1 else { continue }
      var largest = tolerance
      var index: Int? = nil
      for i in (l + 1)..<r {
        let e = error(points[i], points[l], points[r])
        if e > largest {
          largest = e
          index = i
        }
      }
      if let i = index {
        keep.insert(i)
        stack.append((l, i))
        stack.append((i, r))
      }
    }
    return keep.sorted().map { points[$0] }
  }
}
