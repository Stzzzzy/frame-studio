# Frame Studio

自动生成印框、拼图，并按社交平台比例（小红书 3:4、Instagram 4:5、1:1、9:16）裁切或填充的图片处理应用。
Flutter 一套代码，**Windows 桌面版先行**，随后适配 iOS。

完整技术方案见 [docs/plan.md](docs/plan.md)。

## 当前进度

骨架阶段：版面配置数据结构、统一渲染器、EXIF 参数水印文字、一个可选图/预览/导出的编辑页。

```
lib/
  core/
    layout_spec.dart    # 版面配置：比例、槽位、印框、填充方式
    aspect_ratios.dart  # 社交平台比例预设
    renderer.dart       # 预览与导出共用的渲染器
    exif_caption.dart   # 从 EXIF 生成“机型 · 焦距 光圈 快门 ISO”
  ui/
    editor_page.dart    # MVP 编辑页
  main.dart
```

## 本地运行（Windows）

1. 安装 [Flutter](https://docs.flutter.dev/get-started/install/windows) 和 Visual Studio（勾选“使用 C++ 的桌面开发”）。
2. 首次克隆后生成平台目录：
   ```
   flutter create --platforms=windows,ios --project-name frame_studio .
   ```
3. 运行：
   ```
   flutter pub get
   flutter run -d windows
   ```

## iOS

iOS 必须在 macOS 上编译。没有 Mac 时，GitHub Actions（`.github/workflows/build.yml`）会在云端 Mac 上做无签名编译检查；
装到 iPhone 需要 Apple 开发者账号（每年 99 美元）并配置签名后走 TestFlight。
