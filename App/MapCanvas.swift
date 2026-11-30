import MapKit
import SwiftUI

struct MapCanvas: UIViewRepresentable {
  var selected: RoutePoint
  var sample: TargetLocation?
  var route: [RoutePoint]
  var waypoints: [RoutePoint]
  var command: MapCommand
  var mapType: MKMapType
  var drawing: Bool
  var onSelect: (RoutePoint) -> Void
  var onDraw: ([RoutePoint]) -> Void
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeUIView(context: Context) -> MKMapView {
    let map = MKMapView()
    map.delegate = context.coordinator
    map.showsCompass = true
    map.showsScale = true
    map.pointOfInterestFilter = .includingAll
    map.isPitchEnabled = false
    map.isRotateEnabled = false
    let tap = UITapGestureRecognizer(
      target: context.coordinator, action: #selector(Coordinator.tap(_:)))
    tap.delegate = context.coordinator
    let pan = UIPanGestureRecognizer(
      target: context.coordinator, action: #selector(Coordinator.draw(_:)))
    pan.maximumNumberOfTouches = 1
    pan.isEnabled = false
    map.addGestureRecognizer(tap)
    map.addGestureRecognizer(pan)
    context.coordinator.tapGesture = tap
    context.coordinator.drawGesture = pan
    return map
  }
  func updateUIView(_ map: MKMapView, context: Context) {
    let c = context.coordinator
    c.parent = self
    if map.mapType != mapType { map.mapType = mapType }
    map.isScrollEnabled = !drawing
    map.isZoomEnabled = !drawing
    c.tapGesture?.isEnabled = !drawing
    c.drawGesture?.isEnabled = drawing
    if c.route != route {
      c.route = route
      if let overlay = c.routeOverlay { map.removeOverlay(overlay) }
      c.routeOverlay = nil
      if route.count > 1 {
        let line = MKPolyline(coordinates: route.map(\.coordinate), count: route.count)
        c.routeOverlay = line
        map.addOverlay(line)
      }
    }
    if c.waypoints != waypoints {
      map.removeAnnotations(c.waypointPins)
      c.waypoints = waypoints
      c.waypointPins = waypoints.enumerated().map { i, p in
        Pin(point: p, title: "途经点 \(i+1)", kind: .waypoint)
      }
      map.addAnnotations(c.waypointPins)
    }
    if c.selectedPin == nil {
      let pin = Pin(point: selected, title: "目标坐标", kind: .selected)
      c.selectedPin = pin
      map.addAnnotation(pin)
    } else if c.selectedPin?.coordinate.latitude != selected.latitude
      || c.selectedPin?.coordinate.longitude != selected.longitude
    {
      c.selectedPin?.coordinate = selected.coordinate
    }
    if let sample {
      if let pin = c.samplePin {
        pin.coordinate = sample.point.coordinate
      } else {
        let pin = Pin(point: sample.point, title: "模拟位置（App 内）", kind: .sample)
        c.samplePin = pin
        map.addAnnotation(pin)
      }
    } else if let pin = c.samplePin {
      map.removeAnnotation(pin)
      c.samplePin = nil
    }
    if c.lastCommand != command.id {
      let initial = c.lastCommand == nil
      c.lastCommand = command.id
      if command.points.count == 1, let p = command.points.first {
        let span =
          initial ? MKCoordinateSpan(latitudeDelta: 0.035, longitudeDelta: 0.035) : map.region.span
        map.setRegion(MKCoordinateRegion(center: p.coordinate, span: span), animated: !initial)
      } else if !command.points.isEmpty {
        let rect = command.points.reduce(MKMapRect.null) { rect, p in
          let x = MKMapPoint(p.coordinate)
          return rect.union(MKMapRect(x: x.x, y: x.y, width: 1, height: 1))
        }
        map.setVisibleMapRect(
          rect, edgePadding: UIEdgeInsets(top: 65, left: 50, bottom: 70, right: 50), animated: true)
      }
    }
    if !drawing, let overlay = c.strokeOverlay {
      map.removeOverlay(overlay)
      c.strokeOverlay = nil
      c.stroke = []
    }
  }
  final class Pin: NSObject, MKAnnotation {
    enum Kind { case selected, sample, waypoint }
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let title: String?
    let kind: Kind
    init(point: RoutePoint, title: String, kind: Kind) {
      coordinate = point.coordinate
      self.title = title
      self.kind = kind
    }
  }
  final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
    var parent: MapCanvas
    var route = [RoutePoint](), waypoints = [RoutePoint](), stroke = [RoutePoint]()
    var waypointPins = [Pin]()
    var selectedPin: Pin?, samplePin: Pin?
    var routeOverlay: MKPolyline?, strokeOverlay: MKPolyline?
    var lastCommand: UUID?
    weak var tapGesture: UITapGestureRecognizer?
    weak var drawGesture: UIPanGestureRecognizer?
    init(_ parent: MapCanvas) { self.parent = parent }
    @objc func tap(_ gesture: UITapGestureRecognizer) {
      guard let map = gesture.view as? MKMapView, gesture.state == .ended else { return }
      parent.onSelect(RoutePoint(map.convert(gesture.location(in: map), toCoordinateFrom: map)))
    }
    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { gestureRecognizer === tapGesture && otherGestureRecognizer.numberOfTouches < 2 }
    @objc func draw(_ gesture: UIPanGestureRecognizer) {
      guard let map = gesture.view as? MKMapView else { return }
      if gesture.state == .began { stroke = [] }
      if gesture.state == .began || gesture.state == .changed || gesture.state == .ended {
        let p = RoutePoint(map.convert(gesture.location(in: map), toCoordinateFrom: map))
        if p.isValid && stroke.count < 5000
          && (stroke.last.map { GeoMath.distance($0, p) > 0.5 } ?? true)
        {
          stroke.append(p)
        }
        if let overlay = strokeOverlay { map.removeOverlay(overlay) }
        if stroke.count > 1 {
          let line = MKPolyline(coordinates: stroke.map(\.coordinate), count: stroke.count)
          strokeOverlay = line
          map.addOverlay(line)
        }
      }
      if gesture.state == .ended || gesture.state == .cancelled {
        let result = gesture.state == .ended ? stroke : []
        if let overlay = strokeOverlay { map.removeOverlay(overlay) }
        strokeOverlay = nil
        stroke = []
        parent.onDraw(result)
      }
    }
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
      if let line = overlay as? MKPolyline {
        let r = MKPolylineRenderer(polyline: line)
        r.strokeColor = line === strokeOverlay ? .systemOrange : .systemTeal
        r.lineWidth = 5
        r.lineJoin = .round
        r.lineCap = .round
        return r
      }
      return MKOverlayRenderer(overlay: overlay)
    }
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
      guard let pin = annotation as? Pin else { return nil }
      let key = pin.kind == .sample ? "sample" : pin.kind == .selected ? "selected" : "waypoint"
      let view =
        (mapView.dequeueReusableAnnotationView(withIdentifier: key) as? MKMarkerAnnotationView)
        ?? MKMarkerAnnotationView(annotation: pin, reuseIdentifier: key)
      view.annotation = pin
      view.canShowCallout = true
      view.markerTintColor =
        pin.kind == .sample ? .systemTeal : pin.kind == .selected ? .systemIndigo : .systemOrange
      view.glyphImage = UIImage(
        systemName: pin.kind == .sample
          ? "location.fill" : pin.kind == .selected ? "scope" : "circle.fill")
      view.displayPriority = pin.kind == .waypoint ? .defaultHigh : .required
      return view
    }
  }
}
