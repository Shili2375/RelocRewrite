import Foundation

#if canImport(FoundationXML)
  import FoundationXML
#endif

public struct GPXImport: Sendable {
  public let waypoints: [RoutePoint]
  public let tracks: [[RoutePoint]]
  public var preferredRoute: [RoutePoint] { tracks.max(by: { $0.count < $1.count }) ?? waypoints }
}

public enum GPXCodec {
  public static let maxBytes = 20 * 1024 * 1024
  public static func parse(_ data: Data) throws -> GPXImport {
    guard data.count <= maxBytes else { throw CoreError.tooLarge }
    let parser = XMLParser(data: data)
    let reader = Reader()
    parser.shouldProcessNamespaces = true
    parser.shouldResolveExternalEntities = false
    parser.delegate = reader
    guard parser.parse(), reader.validRoot, !reader.invalid else {
      throw reader.tooMany ? CoreError.tooLarge : CoreError.invalidGPX
    }
    let result = GPXImport(
      waypoints: reader.waypoints, tracks: reader.tracks.filter { !$0.isEmpty })
    guard !result.waypoints.isEmpty || !result.tracks.isEmpty else { throw CoreError.invalidGPX }
    return result
  }
  private final class Reader: NSObject, XMLParserDelegate {
    var waypoints = [RoutePoint](), tracks = [[RoutePoint]](), current = [RoutePoint]()
    var point: RoutePoint?, kind = "", text = "", readingElevation = false, validRoot = false,
      invalid = false, tooMany = false, count = 0
    func parser(
      _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
      qualifiedName: String?, attributes: [String: String]
    ) {
      if !validRoot {
        guard name == "gpx" else {
          invalid = true
          parser.abortParsing()
          return
        }
        validRoot = true
      }
      if name == "trkseg" || name == "rte" { current = [] }
      if ["trkpt", "rtept", "wpt"].contains(name) {
        count += 1
        if count > 100_000 {
          tooMany = true
          parser.abortParsing()
          return
        }
        kind = name
        point = nil
        if let lat = attributes["lat"].flatMap(Double.init),
          let lon = attributes["lon"].flatMap(Double.init)
        {
          point = RoutePoint(latitude: lat, longitude: lon)
        }
      }
      if name == "ele" && point != nil {
        text = ""
        readingElevation = true
      }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
      if readingElevation && text.count < 128 { text += string }
    }
    func parser(
      _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
    ) {
      if name == "ele" {
        if let alt = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)), alt.isFinite,
          (-500...50000).contains(alt)
        {
          point?.altitude = alt
        }
        readingElevation = false
      }
      if name == kind && ["trkpt", "rtept", "wpt"].contains(name) {
        if let p = point, p.isValid {
          if kind == "wpt" { waypoints.append(p) } else { current.append(p) }
        }
        point = nil
        kind = ""
      }
      if name == "trkseg" || name == "rte" {
        if !current.isEmpty { tracks.append(current) }
        current = []
      }
    }
  }
  private static func escape(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&apos;")
  }
  private static func num(_ value: Double) -> String {
    String(format: "%.8f", locale: Locale(identifier: "en_US_POSIX"), value)
  }
  private static func pointXML(_ p: RoutePoint, tag: String, time: String? = nil) -> String {
    "<\(tag) lat=\"\(num(p.latitude))\" lon=\"\(num(p.longitude))\"><ele>\(num(p.altitude))</ele>\(time.map { "<time>\($0)</time>" } ?? "")</\(tag)>"
  }
  public static func export(
    points: [RoutePoint], name: String, xcodeWaypoints: Bool = false, speed: Double = 1.4,
    start: Date = Date()
  ) throws -> Data {
    guard !points.isEmpty, points.count <= 100_000, points.allSatisfy(\.isValid), speed.isFinite,
      speed > 0
    else { throw CoreError.invalidGPX }
    let header =
      "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"RelocRewrite\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
    let body: String
    if xcodeWaypoints || points.count == 1 {
      var elapsed = 0.0
      var rows = [String]()
      let date = ISO8601DateFormatter()
      date.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      for i in points.indices {
        if i > 0 { elapsed += max(0.001, GeoMath.distance(points[i - 1], points[i]) / speed) }
        rows.append(
          pointXML(
            points[i], tag: "wpt", time: date.string(from: start.addingTimeInterval(elapsed))))
      }
      body = rows.joined(separator: "\n")
    } else {
      body =
        "<trk><name>\(escape(name))</name><trkseg>\n"
        + points.map { pointXML($0, tag: "trkpt") }.joined(separator: "\n") + "\n</trkseg></trk>"
    }
    let result = Data((header + body + "\n</gpx>\n").utf8)
    guard result.count <= maxBytes else { throw CoreError.tooLarge }
    return result
  }
}
