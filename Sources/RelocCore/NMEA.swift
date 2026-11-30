import Foundation

/// Standard NMEA 0183 text generation for local diagnostics and test fixtures only.
/// Does not transmit data to iOS location services or authenticate an accessory.
public enum NMEAGenerator {
  private static let locale = Locale(identifier: "en_US_POSIX")
  private static func number(_ value: Double, _ format: String) -> String {
    String(format: format, locale: locale, value)
  }
  public static func sentence(_ body: String) -> String {
    let checksum = body.utf8.reduce(UInt8(0), ^)
    return "$" + body + "*" + String(format: "%02X", Int(checksum)) + "\r\n"
  }
  private static func coordinate(_ value: Double, latitude: Bool) -> (String, String) {
    let absValue = abs(value)
    let degrees = floor(absValue)
    var minutes = ((absValue - degrees) * 60 * 10000).rounded() / 10000
    var d = Int(degrees)
    if minutes >= 60 {
      d += 1
      minutes = 0
    }
    return (
      String(format: latitude ? "%02d" : "%03d", d) + number(minutes, "%07.4f"),
      latitude ? (value < 0 ? "S" : "N") : (value < 0 ? "W" : "E")
    )
  }
  public static func locationSentences(_ sample: TargetLocation, at date: Date = Date()) -> [String]
  {
    guard sample.point.isValid, sample.courseDegrees.isFinite, sample.speedKnots.isFinite,
      sample.speedKnots >= 0
    else { return [] }
    let f = DateFormatter()
    f.locale = locale
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "HHmmss.SSS"
    let t = f.string(from: date)
    f.dateFormat = "ddMMyy"
    let day = f.string(from: date)
    let (lat, ns) = coordinate(sample.latitude, latitude: true)
    let (lon, ew) = coordinate(sample.longitude, latitude: false)
    let speed = number(sample.speedKnots, "%.2f")
    let course = number(GeoMath.normalizedHeading(sample.courseDegrees), "%.2f")
    let altitude = number(sample.altitude, "%.1f")
    return [
      sentence("GPRMC,\(t),A,\(lat),\(ns),\(lon),\(ew),\(speed),\(course),\(day),,,A"),
      sentence("GPGGA,\(t),\(lat),\(ns),\(lon),\(ew),1,08,1.0,\(altitude),M,0.0,M,,"),
    ]
  }
}
