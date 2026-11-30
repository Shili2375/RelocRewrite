import MapKit
import SwiftUI
import UniformTypeIdentifiers

@main @MainActor struct RelocRewriteApp: App {
  @StateObject private var model = RelocViewModel()
  @StateObject private var monitor = LocationMonitor()
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      ContentView(model: model, monitor: monitor)
        .tint(.teal)
        .onChange(of: phase) { value in
          if value == .background {
            model.background()
            monitor.stop()
          }
        }
    }
  }
}

extension UTType { static let relocGPX = UTType(filenameExtension: "gpx") ?? .xml }
struct ExportDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.relocGPX, .xml, .json, .data] }
  var data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else { throw CoreError.invalidGPX }
    self.data = data
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

enum SheetKind: String, Identifiable {
  case search, coordinates, library, diagnostics, settings
  var id: String { rawValue }
}

@MainActor struct ContentView: View {
  @ObservedObject var model: RelocViewModel
  @ObservedObject var monitor: LocationMonitor
  @State private var sheet: SheetKind?
  @State private var importing = false
  @State private var exporting = false
  @State private var document = ExportDocument(data: Data())
  @State private var exportType = UTType.relocGPX
  @State private var filename = "reloc-route"
  @State private var name = ""
  @State private var naming = false
  @State private var saveAsRoute = false
  @State private var expanded = true
  var body: some View {
    GeometryReader { proxy in
      VStack(spacing: 0) {
        header
        ZStack(alignment: .topTrailing) {
          MapCanvas(
            selected: model.selected, sample: model.sample,
            route: model.mode == .route ? model.visibleRoute : [],
            waypoints: model.mode == .route ? model.waypoints : [], command: model.mapCommand,
            mapType: model.mapType, drawing: model.drawing, onSelect: { model.select($0) },
            onDraw: { model.applyStroke($0) })
          VStack(spacing: 8) {
            mapButton("location.viewfinder", "聚焦当前位置") { model.focus() }
            if model.mode == .route && model.route.count > 1 {
              mapButton("arrow.up.left.and.arrow.down.right", "显示完整路线") { model.fitRoute() }
            }
            Menu {
              Button("标准地图") { model.mapType = .standard }
              Button("卫星影像") { model.mapType = .satellite }
              Button("混合地图") { model.mapType = .hybrid }
            } label: {
              Image(systemName: "map").frame(width: 42, height: 42).background(
                .regularMaterial, in: RoundedRectangle(cornerRadius: 13))
            }.accessibilityLabel("地图样式")
          }.padding(12)
          if model.drawing {
            VStack {
              HStack {
                Image(systemName: "pencil.tip")
                Text("在地图上连续拖动绘制路线")
                Spacer()
                Button("取消") { model.drawing = false }
              }.font(.footnote.weight(.medium)).padding(12).background(
                .regularMaterial, in: RoundedRectangle(cornerRadius: 12))
              Spacer()
            }.padding(12).padding(.trailing, 48)
          }
          if model.mode == .joystick && model.running {
            VStack {
              Spacer()
              HStack(alignment: .bottom) {
                JoystickPad(
                  active: model.running, onChange: { x, y in model.joystickInput(x: x, y: y) })
                VStack(alignment: .leading, spacing: 6) {
                  Text(model.cruise ? "巡航中" : "摇杆已就绪").font(.caption.weight(.semibold))
                  Button(model.cruise ? "解除巡航" : "锁定巡航") { model.toggleCruise() }.buttonStyle(
                    .borderedProminent
                  ).tint(model.cruise ? .orange : .teal)
                }.padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                Spacer()
              }
            }.padding(12)
          }
        }.frame(maxHeight: .infinity).clipped()
        VStack(spacing: 0) {
          HStack {
            Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 30, height: 4).padding(
              .leading, 4)
            Text(model.running ? "预览运行中" : model.completed ? "路线已完成" : "准备就绪").font(
              .caption.weight(.semibold)
            ).foregroundColor(model.running ? .teal : .secondary)
            Spacer()
            Text("仅 App 内模拟").font(.caption2).foregroundStyle(.secondary)
            Button {
              withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
              Image(systemName: expanded ? "chevron.down" : "chevron.up").frame(
                width: 30, height: 25)
            }.accessibilityLabel(expanded ? "收起控制面板" : "展开控制面板")
          }.padding(.horizontal, 16).padding(.top, 8)
          if expanded {
            ScrollView { controls.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8) }
              .scrollDismissesKeyboard(.interactively).frame(
                maxHeight: min(350, proxy.size.height * 0.43))
          }
          primaryActions.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
        }.background(.background)
      }.background(Color(uiColor: .systemBackground))
    }
    .sheet(item: $sheet) { item in
      switch item {
      case .search:
        SearchSheet(onSelect: {
          model.select($0, center: true)
          sheet = nil
        })
      case .coordinates:
        CoordinateSheet(
          initial: model.activePoint,
          onSelect: {
            model.select($0, center: true)
            sheet = nil
          })
      case .library: LibrarySheet(model: model, onClose: { sheet = nil })
      case .diagnostics: DiagnosticsSheet(model: model, monitor: monitor)
      case .settings: SettingsSheet(model: model)
      }
    }
    .fileImporter(
      isPresented: $importing, allowedContentTypes: [.relocGPX, .xml, .json],
      allowsMultipleSelection: false
    ) { result in
      switch result {
      case .success(let urls): if let url = urls.first { model.importFile(url) }
      case .failure(let e): model.error = e.localizedDescription
      }
    }
    .fileExporter(
      isPresented: $exporting, document: document, contentType: exportType,
      defaultFilename: filename
    ) { result in if case .failure(let e) = result { model.error = e.localizedDescription } }
    .alert(
      "提示", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
    ) {
      Button("确定", role: .cancel) { model.error = nil }
    } message: {
      Text(model.error ?? "")
    }
    .alert(saveAsRoute ? "保存路线" : "收藏地点", isPresented: $naming) {
      TextField("名称", text: $name)
      Button("保存") {
        if saveAsRoute { model.saveRoute(name: name) } else { model.saveFavorite(name: name) }
      }
      Button("取消", role: .cancel) {}
    } message: {
      Text("数据保存在本机，可导出 JSON 备份。")
    }
  }
  var header: some View {
    HStack(spacing: 10) {
      ZStack {
        RoundedRectangle(cornerRadius: 11).fill(Color.teal)
        Image(systemName: "location.north.line.fill").foregroundStyle(.white).font(
          .system(size: 20, weight: .semibold))
      }.frame(width: 40, height: 40)
      VStack(alignment: .leading, spacing: 2) {
        Text("Reloc Rewrite").font(.system(size: 19, weight: .bold))
        Text("定位与轨迹实验室").font(.caption2).foregroundStyle(.secondary)
      }
      Spacer(minLength: 2)
      Button {
        sheet = .search
      } label: {
        Image(systemName: "magnifyingglass").frame(width: 34, height: 36)
      }.disabled(model.running || model.planning).accessibilityLabel("搜索地点")
      Button {
        sheet = .library
      } label: {
        Image(systemName: "star").frame(width: 34, height: 36)
      }.disabled(model.running).accessibilityLabel("收藏与路线")
      Menu {
        Button {
          sheet = .coordinates
        } label: {
          Label("手动输入坐标", systemImage: "number")
        }.disabled(model.running || model.planning)
        Button {
          sheet = .diagnostics
        } label: {
          Label("定位实测与日志", systemImage: "waveform.path")
        }
        Button {
          importing = true
        } label: {
          Label("导入 GPX / JSON", systemImage: "square.and.arrow.down")
        }.disabled(model.running || model.planning)
        Button {
          exportGPX(false)
        } label: {
          Label("导出标准 GPX", systemImage: "square.and.arrow.up")
        }
        Button {
          exportGPX(true)
        } label: {
          Label("导出 Xcode 测试 GPX", systemImage: "hammer")
        }
        Button {
          exportBackup()
        } label: {
          Label("导出 JSON 备份", systemImage: "externaldrive")
        }
        Button {
          sheet = .settings
        } label: {
          Label("关于与设置", systemImage: "info.circle")
        }
      } label: {
        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 34, height: 36)
      }.accessibilityLabel("更多功能")
    }.padding(.horizontal, 14).padding(.vertical, 8).background(.background)
  }
  var controls: some View {
    VStack(alignment: .leading, spacing: 12) {
      Picker("模式", selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
        ForEach(SimulationMode.allCases) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented).disabled(model.running)
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(model.sample == nil ? "目标坐标 (WGS-84)" : "模拟坐标 (WGS-84)").font(.caption)
            .foregroundStyle(.secondary)
          Text(model.activePoint.display).font(
            .system(.subheadline, design: .monospaced).weight(.semibold)
          ).textSelection(.enabled)
          Text("海拔 \(model.activePoint.altitude,specifier:"%.1f") m").font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          saveAsRoute = false
          name = ""
          naming = true
        } label: {
          Image(systemName: "star").frame(width: 38, height: 38).background(
            .thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        }.accessibilityLabel("收藏当前坐标")
      }
      if model.mode == .route { routeControls }
      if model.mode != .fixed { motionControls }
      if model.running || model.completed { telemetry }
    }
  }
  var routeControls: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Label(
          "\(model.route.count) 点 · \(model.routeDistance/1000,specifier:"%.2f") km",
          systemImage: "point.topleft.down.to.point.bottomright.curvepath"
        ).font(.caption.weight(.medium))
        Spacer()
        Button {
          saveAsRoute = true
          name = ""
          naming = true
        } label: {
          Label("保存", systemImage: "bookmark")
        }.font(.caption).disabled(model.route.count < 2)
      }
      Text(model.drawing ? "正在手绘" : "点击地图添加途经点，或选择手绘、道路规划。").font(.caption).foregroundStyle(
        .secondary)
      HStack(spacing: 6) {
        Button {
          model.undo()
        } label: {
          Label("撤销", systemImage: "arrow.uturn.backward").font(.caption)
        }
        Button {
          model.reverseRoute()
        } label: {
          Label("反向", systemImage: "arrow.left.arrow.right").font(.caption)
        }
        Button {
          model.drawing.toggle()
        } label: {
          Label(model.drawing ? "退出手绘" : "手绘", systemImage: "pencil.tip").font(.caption)
        }
        Button(role: .destructive) {
          model.clearRoute()
        } label: {
          Image(systemName: "trash").font(.caption)
        }.accessibilityLabel("清空路线")
      }.buttonStyle(.bordered).disabled(model.running || model.planning)
      HStack {
        Button {
          model.planRoad()
        } label: {
          if model.planning {
            ProgressView().controlSize(.small)
          } else {
            Label("道路规划", systemImage: "point.3.connected.trianglepath.dotted")
          }
        }.buttonStyle(.bordered).font(.caption).disabled(
          model.running || model.planning || model.waypoints.count < 2)
        if model.planning { Button("取消") { model.cancelPlanning() }.font(.caption) }
        Spacer()
        Picker("循环", selection: $model.loopMode) {
          ForEach(RouteLoopMode.allCases) { Text($0.label).tag($0) }
        }.labelsHidden().disabled(model.running)
      }
      HStack(spacing: 10) {
        TextField("目标 km（可空）", text: $model.targetDistanceText).keyboardType(.decimalPad)
        TextField("目标圈数（可空）", text: $model.targetLapsText).keyboardType(.numberPad)
      }.textFieldStyle(.roundedBorder).font(.caption).disabled(model.running)
    }
  }
  var motionControls: some View {
    VStack(spacing: 4) {
      HStack {
        Text("运动速度").font(.caption.weight(.medium))
        Spacer()
        Picker("运动类型", selection: Binding(get: { model.preset }, set: { model.choosePreset($0) })) {
          ForEach(RouteTransportPreset.allCases) { Text($0.label).tag($0) }
        }.labelsHidden()
        Text("\(model.speed*3.6,specifier:"%.1f") km/h").font(.caption.monospacedDigit())
          .foregroundStyle(.teal)
      }
      Slider(value: $model.speed, in: 0.1...100, step: 0.1).accessibilityLabel("移动速度")
    }
  }
  var telemetry: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text("已移动 \(model.distance/1000,specifier:"%.3f") km")
        Spacer()
        Text("\((model.sample?.speedMetersPerSecond ?? 0)*3.6,specifier:"%.1f") km/h")
        if model.mode == .route { Text("· \(model.laps) 圈") }
      }.font(.caption.monospacedDigit())
      if model.mode == .route { ProgressView(value: model.progress).tint(.teal) }
    }.padding(10).background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
  }
  var primaryActions: some View {
    HStack(spacing: 10) {
      if model.running {
        if model.mode == .route {
          Button {
            model.togglePause()
          } label: {
            Label(
              model.paused ? "继续" : "暂停", systemImage: model.paused ? "play.fill" : "pause.fill"
            ).frame(maxWidth: .infinity, minHeight: 28)
          }.buttonStyle(.bordered)
        }
        Button(role: .destructive) {
          model.stop()
        } label: {
          Label("停止预览", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 28)
        }.buttonStyle(.borderedProminent).tint(.red)
      } else {
        Button {
          model.start()
        } label: {
          Label("开始\(model.mode.rawValue)预览", systemImage: "play.fill").frame(
            maxWidth: .infinity, minHeight: 28)
        }.buttonStyle(.borderedProminent).disabled(!model.canStart)
      }
    }.font(.headline).controlSize(.large)
  }
  func mapButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 17, weight: .semibold)).frame(
        width: 42, height: 42
      ).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
    }.accessibilityLabel(label)
  }
  func exportGPX(_ xcode: Bool) {
    do {
      document = ExportDocument(data: try model.exportGPX(xcode: xcode))
      exportType = .relocGPX
      filename = xcode ? "reloc-xcode-test" : "reloc-route"
      exporting = true
    } catch { model.error = error.localizedDescription }
  }
  func exportBackup() {
    do {
      document = ExportDocument(data: try model.exportArchive())
      exportType = .json
      filename = "reloc-backup"
      exporting = true
    } catch { model.error = error.localizedDescription }
  }
}

struct JoystickPad: View {
  var active: Bool
  var onChange: (Double, Double) -> Void
  @State private var offset: CGSize = .zero
  var body: some View {
    ZStack {
      Circle().fill(.regularMaterial)
      Circle().strokeBorder(Color.teal.opacity(0.6), lineWidth: 2)
      Circle().strokeBorder(
        Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 4])
      ).padding(16)
      VStack {
        Image(systemName: "chevron.up")
        Spacer()
        Image(systemName: "chevron.down")
      }.font(.caption).foregroundStyle(.secondary).padding(9)
      HStack {
        Image(systemName: "chevron.left")
        Spacer()
        Image(systemName: "chevron.right")
      }.font(.caption).foregroundStyle(.secondary).padding(9)
      Circle().fill(Color.teal).frame(width: 44, height: 44).overlay(
        Image(systemName: "circle.dotted").foregroundStyle(.white)
      ).shadow(radius: 3).offset(offset)
    }.frame(width: 132, height: 132).contentShape(Circle()).gesture(
      DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { v in
        let dx = v.location.x - 66
        let dy = v.location.y - 66
        let r = max(1, hypot(dx, dy))
        let scale = min(1, 40 / r)
        offset = CGSize(width: dx * scale, height: dy * scale)
        onChange(Double(offset.width / 40), Double(-offset.height / 40))
      }.onEnded { _ in
        offset = .zero
        onChange(0, 0)
      }
    ).accessibilityLabel("360 度摇杆").accessibilityHint("拖动改变移动方向和速度").disabled(!active)
  }
}
