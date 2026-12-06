# Frame Studio

自动生成印框、拼图，并按社交平台比例（小红书 3:4、Instagram 4:5、1:1、9:16）裁切或填充的图片处理应用。
Flutter 一套代码，**Windows 桌面版先行**，随后适配 iOS。

完整技术方案见 [docs/plan.md](docs/plan.md)。

## 功能

- **印框**：白边、拍立得、相机参数水印。数码照片自动读 EXIF；胶片扫描件可手动填写机身、镜头、胶卷、光圈快门，并保存常用预设。
- **拼图模板（按格子比例）**：三张 / 两张 XPan（65:24）纵向、九宫格、四宫格、3:4 并排等。
- **比例**：通用比例（1:1、4:5、3:4、9:16、16:9…）+ 按平台分组（Instagram、微信、小红书）。
- **切图**：一张图（如星空全景）切成 3×3 / 1×3 / 2×3 等，按从左到右、从上到下编号导出。
- **不损失分辨率**：导出尺寸按原图像素计算（每张照片以不低于 1:1 的像素比例绘制），PNG 无损保存；切图直接取原图像素。

```
lib/
  core/
    layout_spec.dart    # 版面配置：比例、槽位、印框、填充方式
    aspect_ratios.dart  # 通用 + 平台比例预设
    collage_templates.dart # 拼图模板（格子比例）
    split.dart          # 单图切割
    shot_info.dart      # 拍摄参数（EXIF / 胶片手动）与预设
    renderer.dart       # 预览与导出共用的渲染器
    exif_caption.dart   # 从 EXIF 读取拍摄参数
  ui/
    editor_page.dart    # 编辑页（印框/拼图、切图两种模式）
    shot_info_panel.dart # 拍摄参数编辑面板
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

## 本地编译 Windows 版

需要先打开 Windows 的“开发人员模式”（设置 → 系统 → 开发者选项）。然后运行：

```
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
```

脚本会拉最新代码、首次自动生成 windows 目录、编译，并打开输出文件夹
`build\windows\x64\runner\Release\`（拷到别的电脑要拷整个文件夹）。

云端编译（GitHub Actions）已改为只手动触发：Actions → build → Run workflow。

## iOS

iOS 必须在 macOS 上编译。没有 Mac 时，GitHub Actions（`.github/workflows/build.yml`）会在云端 Mac 上做无签名编译检查；
装到 iPhone 需要 Apple 开发者账号（每年 99 美元）并配置签名后走 TestFlight。
