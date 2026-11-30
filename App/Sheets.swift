import MapKit
import SwiftUI

@MainActor struct CoordinateSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var latitude: String
  @State private var longitude: String
  @State private var altitude: String
  var onSelect: (RoutePoint) -> Void
  init(initial: RoutePoint, onSelect: @escaping (RoutePoint) -> Void) {
    _latitude = State(initialValue: String(initial.latitude))
    _longitude = State(initialValue: String(initial.longitude))
    _altitude = State(initialValue: String(initial.altitude))
    self.onSelect = onSelect
  }
  var point: RoutePoint? {
    guard let a = Double(latitude), let b = Double(longitude),
      let c = altitude.isEmpty ? 0 : Double(altitude)
    else { return nil }
    let p = RoutePoint(latitude: a, longitude: b, altitude: c)
    return p.isValid ? p : nil
  }
  var body: some View {
    NavigationStack {
      Form {
        Section("WGS-84 经纬度") {
          TextField("纬度 -90 至 90", text: $latitude).keyboardType(.numbersAndPunctuation)
          TextField("经度 -180 至 180", text: $longitude).keyboardType(.numbersAndPunctuation)
          TextField("海拔（米，默认 0）", text: $altitude).keyboardType(.numbersAndPunctuation)
        }
        Section {
          Text("本版本只接收 WGS-84 坐标，不自动反算 GCJ-02。海拔需手工填写。").font(.footnote).foregroundStyle(.secondary)
        }
        Button("应用坐标") { if let point { onSelect(point) } }.disabled(point == nil)
      }.navigationTitle("手动输入坐标").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
      }
    }
  }
}

@MainActor struct SearchSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @State private var results: [MKMapItem] = []
  @State private var loading = false
  @State private var error: String?
  @State private var task: Task<Void, Never>?
  @State private var activeSearch: MKLocalSearch?
  @State private var requestID = UUID()
  var onSelect: (RoutePoint) -> Void
  var body: some View {
    NavigationStack {
      List {
        Section {
          HStack {
            TextField("搜索地点、地址", text: $query).submitLabel(.search).onSubmit { search() }
            Button("搜索") { search() }.disabled(
              query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
          if loading { ProgressView("正在搜索 Apple 地图") }
          if let error { Text(error).foregroundStyle(.secondary).font(.footnote) }
        }
        Section {
          ForEach(Array(results.enumerated()), id: \.offset) { item in
            Button {
              let p = RoutePoint(item.element.placemark.coordinate)
              if p.isValid { onSelect(p) }
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(item.element.name ?? "未知地点").foregroundStyle(.primary)
                Text(item.element.placemark.title ?? "").font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        }
      }.navigationTitle("搜索地点").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
      }.onDisappear {
        task?.cancel()
        activeSearch?.cancel()
      }
    }
  }
  func search() {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    task?.cancel()
    activeSearch?.cancel()
    let id = UUID()
    requestID = id
    loading = true
    error = nil
    results = []
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = text
    let local = MKLocalSearch(request: request)
    activeSearch = local
    task = Task { @MainActor in
      defer {
        if requestID == id {
          loading = false
          activeSearch = nil
        }
      }
      do {
        let response = try await local.start()
        guard !Task.isCancelled, requestID == id else { return }
        results = response.mapItems
        if results.isEmpty { error = "没有找到匹配地点。" }
      } catch {
        if !Task.isCancelled, requestID == id { self.error = "搜索失败：\(error.localizedDescription)" }
      }
    }
  }
}

@MainActor struct LibrarySheet: View {
  @ObservedObject var model: RelocViewModel
  var onClose: () -> Void
  var body: some View {
    NavigationStack {
      List {
        Section("收藏地点 · \(model.favorites.count)") {
          if model.favorites.isEmpty {
            Text("在地图控制面板点击星标添加收藏。").font(.footnote).foregroundStyle(.secondary)
          }
          ForEach(model.favorites) { f in
            Button {
              model.loadFavorite(f)
              onClose()
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(f.name).foregroundStyle(.primary)
                Text(f.point.display).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
              }
            }
          }.onDelete { indices in model.deleteFavorites(Set(indices.map { model.favorites[$0].id }))
          }
        }
        Section("常用路线 · \(model.savedRoutes.count)") {
          if model.savedRoutes.isEmpty {
            Text("绘制路线后点击保存。").font(.footnote).foregroundStyle(.secondary)
          }
          ForEach(model.savedRoutes) { r in
            Button {
              model.loadRoute(r)
              onClose()
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(r.name).foregroundStyle(.primary)
                Text(
                  "\(r.preset.label) · \(r.totalDistanceMeters/1000,specifier:"%.2f") km · \(r.loopMode.label)"
                ).font(.caption).foregroundStyle(.secondary)
              }
            }
          }.onDelete { indices in model.deleteRoutes(Set(indices.map { model.savedRoutes[$0].id }))
          }
        }
      }.navigationTitle("收藏与路线").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("关闭", action: onClose) }
        ToolbarItem(placement: .primaryAction) { EditButton() }
      }
    }
  }
}

@MainActor struct DiagnosticsSheet: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var model: RelocViewModel
  @ObservedObject var monitor: LocationMonitor
  var body: some View {
    NavigationStack {
      List {
        Section("系统 CoreLocation 实测") {
          Text(monitor.status).font(.footnote).foregroundStyle(.secondary)
          if let location = monitor.location {
            LabeledContent(
              "经纬度", value: RoutePoint(location.coordinate, altitude: location.altitude).display
            ).font(.caption)
            LabeledContent(
              "水平精度",
              value: location.horizontalAccuracy >= 0
                ? "\(Int(location.horizontalAccuracy.rounded())) m" : "无效")
            LabeledContent(
              "外设来源", value: monitor.source(location.sourceInformation?.isProducedByAccessory))
            LabeledContent(
              "软件模拟", value: monitor.source(location.sourceInformation?.isSimulatedBySoftware))
          }
          Button(monitor.monitoring ? "停止实测" : "开始实测") {
            if monitor.monitoring { monitor.stop() } else { monitor.start() }
          }
          if let location = monitor.location {
            Button("使用系统实测坐标为预览起点") {
              model.select(
                RoutePoint(location.coordinate, altitude: max(-500, min(50000, location.altitude))),
                center: true)
              dismiss()
            }.disabled(model.running || model.planning)
          }
        }
        Section("本地 NMEA 日志 · \(model.logs.count)") {
          Text("下列 NMEA 是模拟引擎生成的测试文本，不代表已发送给系统或通过外设认证。").font(.caption).foregroundStyle(.secondary)
          Button("清空日志", role: .destructive) { model.clearLogs() }
          if model.logs.isEmpty {
            Text("启动预览后自动生成日志。").foregroundStyle(.secondary)
          } else {
            ForEach(Array(model.logs.enumerated().reversed()), id: \.offset) { row in
              Text(row.element).font(.system(.caption2, design: .monospaced)).textSelection(
                .enabled)
            }
          }
        }
      }.navigationTitle("定位实测与日志").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
      }.onDisappear { monitor.stop() }
    }
  }
}

@MainActor struct SettingsSheet: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var model: RelocViewModel
  var body: some View {
    NavigationStack {
      Form {
        Section("运行方式") {
          LabeledContent("版本", value: "0.1.0")
          LabeledContent("定位输出", value: "App 内模拟")
          LabeledContent("系统注入", value: "未实现")
          LabeledContent("后台行为", value: "进入后台停止预览")
        }
        Section("地图和坐标") {
          Picker("地图样式", selection: $model.mapType) {
            Text("标准").tag(MKMapType.standard)
            Text("卫星").tag(MKMapType.satellite)
            Text("混合").tag(MKMapType.hybrid)
          }
          Text("地图、搜索和道路规划使用 Apple MapKit，需要网络。步行与跑步共用步行规划。骑行路线可手绘或导入 GPX。").font(.footnote)
            .foregroundStyle(.secondary)
        }
        Section("隐私与测试") {
          Text("收藏及轨迹仅保存在本机。系统定位权限只在用户点击开始实测时申请。搜索及路线规划可能向 Apple 发送查询坐标。没有集成原 IPA 的私钥、证书或私有外设框架。")
            .font(.footnote)
          Text("可导出 Xcode GPX 文件，用于自有应用在 Xcode 调试环境中测试位置事件。Xcode GPX 功能受设备、SDK 和系统版本约束。").font(
            .footnote)
        }
      }.navigationTitle("关于与设置").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
      }
    }
  }
}
