# Reloc Rewrite 0.1.0

独立 SwiftUI 实现，用于 App 内部定位、路线和运动预览与测试数据生成。不是系统级虚拟定位软件。没有原应用二进制、私钥、证书、签名或私有框架。

## 功能

- Apple MapKit 地图、搜索、手动 WGS-84 坐标输入、卫星与混合地图。
- 定点预览、轨迹插值、360° 摇杆和巡航。
- 路线手绘、途经点、反向、撤销和步行/驾车道路规划。
- 运动速度、单次/折返/闭合循环及距离和圈数限制。
- 收藏和路线存储、JSON 备份、GPX 导入导出。
- CoreLocation 实测与来源读取、本地 NMEA 测试日志。
- 进入后台停止预览，不向系统注入定位。

## GitHub Actions

每次提交到 main 分支自动运行 macOS 编译，也可手动运行 Build Reloc Rewrite iOS 工作流。先执行 Swift Package 的 12 项核心测试，然后使用 Xcode 编译 iOS Release，上传未签名 IPA 和构建日志。产物保留 7 天。IPA 需要合法签名后才可安装到设备。

## 本地开发

打开 RelocRewrite.xcodeproj，选择 RelocRewrite scheme，使用 Xcode 15 或更新版本进行编译。最低支持 iOS 16。真机运行需要自己的开发者签名。核心 Swift Package 可在 Linux 或 macOS 执行 swift test。示例 GPX 位于 Examples/。

## 限制

本地模拟和系统定位实测分开显示。没有 MFi/iAP2 通信、系统定位注入、后台保活或防回弹功能；本项目不可视为原应用完整替代品。仅经过核心测试、Swift 语法和项目配置检查，首次 iOS SDK 构建由 GitHub Actions 验证。公开仓库保留重写源码，原始逆向报告及原 IPA 不公开。App 图标按原重写版设计重新生成，非原始 PNG 的逐字节副本。
