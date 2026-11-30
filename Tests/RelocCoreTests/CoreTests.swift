import XCTest

@testable import RelocCore

final class CoreTests: XCTestCase {
  let a = RoutePoint(latitude: 0, longitude: 0, altitude: 10)
  let b = RoutePoint(latitude: 0, longitude: 0.01, altitude: 30)
  func testGeodesic() {
    XCTAssertEqual(GeoMath.distance(a, b), 1111.95, accuracy: 0.1)
    XCTAssertEqual(GeoMath.bearing(a, b), 90, accuracy: 0.0001)
    let p = GeoMath.interpolate(a, b, fraction: 0.5)
    XCTAssertEqual(p.longitude, 0.005, accuracy: 1e-8)
    XCTAssertEqual(p.altitude, 20)
    let c = RoutePoint(latitude: 0, longitude: 179.99)
    let d = RoutePoint(latitude: 0, longitude: -179.99)
    XCTAssertEqual(GeoMath.distance(c, d), 2223.9, accuracy: 0.2)
    XCTAssertEqual(abs(GeoMath.interpolate(c, d, fraction: 0.5).longitude), 180, accuracy: 1e-7)
  }
  func testOnceAndPause() throws {
    var e = try TrajectoryEngine(points: [a, a, b], loopMode: .once, speed: 10)
    XCTAssertEqual(e.advance(seconds: 20).cumulativeTraveledMeters, 200, accuracy: 0.001)
    e.setPaused(true)
    XCTAssertEqual(e.advance(seconds: 10).cumulativeTraveledMeters, 200)
    XCTAssertEqual(e.snapshot.currentLocation.speedKnots, 0)
    e.setPaused(false)
    let p = e.advance(seconds: 120)
    XCTAssertTrue(p.isCompleted)
    XCTAssertEqual(p.progress, 1, accuracy: 1e-9)
    XCTAssertEqual(p.currentLocation.point, b)
  }
  func testRoundTrip() throws {
    var e = try TrajectoryEngine(points: [a, b], loopMode: .roundTrip, speed: 10, targetLaps: 1)
    let p = e.advance(seconds: e.totalDistance * 1.5 / 10)
    XCTAssertTrue(p.isReversing)
    XCTAssertEqual(p.progress, 0.5, accuracy: 1e-8)
    XCTAssertEqual(p.currentLocation.courseDegrees, 270, accuracy: 1e-8)
    let q = e.advance(seconds: e.totalDistance / 10)
    XCTAssertTrue(q.isCompleted)
    XCTAssertEqual(q.lapCount, 1)
    XCTAssertEqual(q.currentLocation.point, a)
  }
  func testClosedAndDistanceLimit() throws {
    var e = try TrajectoryEngine(points: [a, b], loopMode: .closed, speed: 10, targetDistance: 500)
    XCTAssertEqual(e.totalDistance, GeoMath.distance(a, b) * 2, accuracy: 0.01)
    let p = e.advance(seconds: 100)
    XCTAssertTrue(p.isCompleted)
    XCTAssertEqual(p.cumulativeTraveledMeters, 500)
  }
  func testInvalidInput() {
    XCTAssertThrowsError(try TrajectoryEngine(points: [a, a], loopMode: .once, speed: 1))
    XCTAssertThrowsError(try TrajectoryEngine(points: [a, b], loopMode: .once, speed: .nan))
    XCTAssertFalse(RoutePoint(latitude: 91, longitude: 0).isValid)
  }
  func testJoystickCruise() {
    var j = JoystickEngine(start: a, maxSpeed: 5)
    j.setInput(x: 1, y: 0)
    let p = j.advance(seconds: 1)
    XCTAssertEqual(p.courseDegrees, 90, accuracy: 1e-9)
    XCTAssertEqual(GeoMath.distance(a, p.point), 5, accuracy: 1e-6)
    j.setCruise(true)
    j.setInput(x: 0, y: 0)
    _ = j.advance(seconds: 1)
    XCTAssertEqual(j.traveled, 10, accuracy: 1e-6)
    j.setCruise(false)
    _ = j.advance(seconds: 1)
    XCTAssertEqual(j.traveled, 10, accuracy: 1e-6)
  }
  func testJoystickLockAfterRelease() {
    var j = JoystickEngine(start: a, maxSpeed: 5)
    j.setCruise(true)
    XCTAssertFalse(j.cruiseLocked)
    j.setInput(x: 0, y: 1)
    j.setInput(x: 0, y: 0)
    XCTAssertEqual(j.advance(seconds: 1).speedMetersPerSecond, 0)
    j.setCruise(true)
    XCTAssertTrue(j.cruiseLocked)
    XCTAssertEqual(j.advance(seconds: 1).speedMetersPerSecond, 5, accuracy: 1e-8)
  }
  func testGPXTrackRoundTrip() throws {
    let data = try GPXCodec.export(points: [a, b], name: "A & B")
    XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("A &amp; B"))
    XCTAssertEqual(try GPXCodec.parse(data).preferredRoute, [a, b])
    let xcode = try GPXCodec.export(
      points: [a, b], name: "route", xcodeWaypoints: true, start: Date(timeIntervalSince1970: 0))
    let parsed = try GPXCodec.parse(xcode)
    XCTAssertEqual(parsed.waypoints, [a, b])
    XCTAssertTrue(String(decoding: xcode, as: UTF8.self).contains("1970-01-01T00:00:00"))
  }
  func testGPXSeparateTracksAndInvalidPoints() throws {
    let data = Data(
      "<gpx><trk><trkseg><trkpt lat='0' lon='0'/><trkpt lat='0' lon='1'/></trkseg><trkseg><trkpt lat='99' lon='0'/><trkpt lat='1' lon='1'/></trkseg></trk></gpx>"
        .utf8)
    let p = try GPXCodec.parse(data)
    XCTAssertEqual(p.tracks.map(\.count), [2, 1])
    XCTAssertEqual(p.preferredRoute.count, 2)
    XCTAssertThrowsError(try GPXCodec.parse(Data("<bad/>".utf8)))
  }
  func testSimplification() {
    let mid = GeoMath.interpolate(a, b, fraction: 0.5)
    XCTAssertEqual(GeoMath.simplify([a, mid, b], tolerance: 1), [a, b])
    let off = RoutePoint(latitude: 0.001, longitude: 0.005)
    XCTAssertEqual(GeoMath.simplify([a, off, b], tolerance: 1).count, 3)
  }
  func testNMEA() {
    XCTAssertEqual(
      NMEAGenerator.sentence("GPGLL,4916.45,N,12311.12,W,225444,A,"),
      "$GPGLL,4916.45,N,12311.12,W,225444,A,*1D\r\n")
    let p = TargetLocation(
      point: RoutePoint(latitude: -33.5, longitude: 151.25, altitude: 12), courseDegrees: 90,
      speedMetersPerSecond: 1)
    let lines = NMEAGenerator.locationSentences(p, at: Date(timeIntervalSince1970: 0))
    XCTAssertEqual(lines.count, 2)
    XCTAssertTrue(lines[0].contains("3330.0000,S,15115.0000,E"))
    XCTAssertTrue(lines[1].contains(",12.0,M,"))
  }
  func testArchiveValidation() throws {
    let route = SavedRoute(name: "Sample", points: [a, b])
    let f = FavoriteLocation(name: "Home", point: a)
    let archive = RelocBackupArchive(favorites: [f], savedRoutes: [route])
    let decoded = try JSONDecoder().decode(
      RelocBackupArchive.self, from: JSONEncoder().encode(archive))
    XCTAssertEqual(try decoded.validated(), archive)
    var wrong = archive
    wrong.version = 999
    XCTAssertThrowsError(try wrong.validated())
  }
}
