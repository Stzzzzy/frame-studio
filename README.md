# Frame Studio

给照片自动加印框、印拍摄参数，做拼图，并按社交平台比例裁切或填充的桌面图片处理工具。
用 Flutter 一套代码开发，**Windows 桌面版先行**，之后适配 iOS。全部在本地处理，不上传任何照片。

技术方案见 [docs/plan.md](docs/plan.md)。

## 功能概览

应用顶部有三个模式：**印框**、**拼图**、**切图**。照片导入后都放在下方的**候选区**里，三个模式共用。

### 印框

- **边框样式**：参数栏（底部信息栏，左边机身镜头、右边参数日期）、拍立得（底边加厚）、等宽边、模糊卡片（原图模糊做背景）、无框。
- **拍摄参数（EXIF）**：数码照片自动读取机身、镜头、焦距、光圈、快门、ISO、日期；胶片扫描件没有 EXIF，可以手动填写，也可以“应用到全部选用照片”。
- **自定义排版**：每个字段可以拖到任意一行、调整前后顺序或隐藏，支持多行排列，随时“恢复默认排版”。
- **文字样式**：可选字体（Inter、Manrope、IBM Plex、DM Sans、Montserrat）、文字大小、文字颜色（自动 / 最近使用 / 自定义取色）、对齐方式、文字带底色。
- **无框也能印参数**：放在照片下方留白处，或直接叠在照片上（上方或下方）。
- **品牌字标**：Sony、Hasselblad、Leica、Fujifilm、Nikon、Canon、Ricoh 等相机品牌，以及 Kodak、Fujifilm、Ilford、CineStill 等胶卷品牌，用开源字体模拟字标风格；也可以导入自己的 Logo 图片替代。
- **胶卷预设**：内置分组预设，包括
  - C41 彩色负片：Portra、Ektar、Gold、UltraMax、Superia、CineStill 800T / 400D 等
  - ECN-2 电影卷：Kodak Vision3 50D / 250D / 200T / 500T、CineStill 50D 等
  - E6 反转片：Velvia、Provia、Ektachrome，以及一些停产经典型号
  - 黑白：HP5、FP4、Delta 3200、Tri-X、T-Max、Acros、Kodak Double-X 5222 等

  常用的机身 + 镜头 + 胶卷组合可以“保存为我的预设”。
- **圆角**：照片默认直角，可用滑块加圆角。
- **批量导出**：预览当前选中的照片，导出时候选区里勾选的每一张各自加框。

### 拼图

- **模板**：按格子比例设计，分类展示
  - XPan 宽幅（65:24）：2 / 3 / 4 / 5 张纵向
  - 宫格：四宫格、九宫格（1:1）
  - 并排：两张 / 三张 3:4、两张 3:2 纵向
- **推荐组合**：模板 + 平台比例一键套用，比如“5 张 XPan → 小红书全屏 9:16”“3 张 XPan → Instagram 4:5”“九宫格 → 朋友圈 1:1”。
- **自由网格**：自定义行列和每格比例。
- **纯拼接**：每张照片保持原比例不裁切，上下拼或左右拼成长图。
- **格子内调整**：在预览上拖动照片调整裁切位置，滚轮或双指缩放；格子之间可以拖动交换，也可以单独移除某一格。
- 可选分割线 / 边框颜色，以及印框和拍摄参数。

### 比例：裁切与填充

- **通用比例**：原比例、1:1、4:5、3:4、2:3、9:16、3:2、4:3、16:9。
- **按平台分组**：Instagram（4:5、1:1、3:4 网格预览、9:16、1.91:1）、微信（朋友圈 1:1 / 3:4 / 9:16、公众号封面 2.35:1）、小红书（3:4、1:1、4:3、9:16），并显示平台推荐尺寸作参考。
- **放进画布的方式**：裁切铺满、完整 + 纯色填充、完整 + 模糊背景填充。
- 印框和平台比例同时使用时只保留一层边，不会出现双重白边。

### 切图

- 把一张图（比如全景、星空）切成多张，内置九宫格 3×3、1 行 3 张、2 行 3 张、2×2 等，也可以自定义行列（最多 10×10）。
- **原图比例模式**：整张图按行列平均切开，不裁掉任何部分（比如 1 行 4 列就竖着切成 4 条）。
- **指定比例模式**：在预览上拖动选择切割区域，滚轮或滑块调整大小。
- 按从左到右、从上到下编号导出；也可以“加入候选区”，直接拿去拼图。
- 超大长图会用缩小版预览，导出时在后台按原图全分辨率切。

### 导入与导出

- **格式**：JPG、PNG、HEIC/HEIF、WebP、BMP、TIFF。支持 16 位 TIFF 扫描件（自己写了 TIFF 读取器，兼容 Photoshop / Lightroom / 扫描仪常见的 LZW、ZIP、预测器、分块、平面排列、浮点、透明通道等写法），切图保留 16 位。
- **导入方式**：把照片拖进窗口，或点候选区导入。
- **进度条**：导入显示“已完成 / 总数 + 百分比”，导出和切图显示步骤和百分比。
- **两种导出尺寸**：原图（按原图像素计算尺寸，PNG 无损）或社交媒体小文件（长边 2160 的高质量 JPEG，文件小很多，发到平台上看不出区别）。可设置导出后自动打开文件夹。
- **超大画布**：分块渲染再拼接，上亿像素的印框 / 拼图也能按原分辨率导出。
- **取消导出**：导出进度条旁边有“取消导出”按钮，已经导出好的文件会保留。
- **出错有提示**：导入或导出失败时弹窗说明原因，并写入日志文件，不会悄悄导出一张黑图。

### 候选区

- 照片多时，拖动候选区底部的滚动条，或把鼠标放在候选区上滚动滚轮，就能左右翻。
- 点击选中，**Ctrl 点击多选，Shift 点击连选，Ctrl+A 全选**，Esc 取消选择。
- 多选后可以批量勾选 / 取消勾选 / 删除（Delete 键也可以删除）。
- 拼图时可以按候选区顺序一键重新填充格子。

## 使用方法

1. **打开程序**：双击桌面上的 **Frame Studio** 快捷方式（指向 `build\windowsdunner\Releaserame_studio.exe`）。
2. **导入照片**：把照片拖进窗口，或点候选区右边的 **+**。导入的照片都放在底部候选区，三个模式共用。
3. **选模式**：顶部切换 **印框 / 拼图 / 切图**，在右侧设置栏调整样式、比例、文字等，中间是实时预览。
   - 印框：候选区里打勾的照片会各自加框导出；点缩略图切换预览哪一张。
   - 拼图：选模板后，照片按候选区顺序填进格子；在预览上拖动调位置，滚轮缩放，把一个格子拖到另一个格子上可以交换。
   - 切图：选好行列，在预览上拖动选择区域，导出后按从左到右、从上到下编号。
4. **设置输出文件夹**：点顶部的 **输出** 按钮选一次，之后会记住。
5. **选导出尺寸**：点导出按钮左边的 **⋮**：
   - **导出原图**：原分辨率 PNG，无损，适合存档和打印；
   - **导出社交媒体小文件**：长边 2160 的高质量 JPEG（质量 88），适合发朋友圈、小红书、Instagram。
   选过一次会记住，导出按钮上会显示当前是“原分辨率”还是“小文件”。
6. **导出**：点 **导出**。进度条显示当前步骤；想停下来就点旁边的 **取消导出**。

**出问题时**：导入或导出失败会弹窗说明原因，弹窗里的“打开日志位置”可以直接找到日志文件：

```
%APPDATA%\com.examplerame_studio\logsrame_studio.log
```

反馈问题时把这个文件一起发过来，能更快定位。

## 本地编译 Windows 版（推荐）

日常在自己电脑上编译，不消耗 GitHub Actions 分钟数。

**准备环境（只需一次）：**

1. 安装 [Flutter SDK](https://docs.flutter.dev/get-started/install/windows)，并把 `flutter\bin` 加到 PATH。
2. 安装 [Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/)（或完整的 Visual Studio），勾选 **“使用 C++ 的桌面开发”（Desktop development with C++）** 工作负载。
3. 打开 Windows **开发人员模式**：设置 → 系统 → 开发者选项（Flutter 插件需要创建符号链接）。

**编译：** 在仓库根目录运行

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
```

脚本会依次：`git pull` 拉最新代码 → 首次运行时用 `flutter create` 生成 `windows/` 平台目录 → `flutter pub get` → `flutter build windows --release` → 打开输出文件夹：

```
build\windows\x64\runner\Release\frame_studio.exe
```

拷到别的电脑时要拷**整个 `Release` 文件夹**，不能只拷 exe。编译前先关掉正在运行的 Frame Studio，否则新的 exe 写不进去。

**开发调试：**

```powershell
flutter pub get
flutter run -d windows
flutter test        # 运行单元测试
```

## 云端编译（GitHub Actions）

为了节省分钟数（私有仓库中 Windows 按 2 倍、macOS 按 10 倍计费），推送代码**不会**自动编译，只能手动触发：

1. 打开仓库的 **Actions** → 左侧选择 **build** → 点 **Run workflow**。
2. 默认只编译 Windows：跑测试并生成 Release，产物在运行页面的 Artifacts 里下载（`frame-studio-windows`，保留 14 天）。
3. 勾选 **ios** 才会额外在云端 Mac 上做 iOS 无签名编译检查。

配置文件：[`.github/workflows/build.yml`](.github/workflows/build.yml)。

## iOS

iOS 必须在 macOS 上编译。没有 Mac 时可以用上面的云端编译检查能否通过；
真正装到 iPhone 需要 Apple 开发者账号（每年 99 美元），配置签名后通过 TestFlight 分发。

## 项目结构

```
lib/
  main.dart
  core/
    layout_spec.dart        # 版面配置：比例、槽位、印框、填充方式、文字排版
    renderer.dart           # 预览与导出共用的渲染器
    aspect_ratios.dart      # 通用 + 平台比例预设
    collage_templates.dart  # 拼图模板、推荐组合、纯拼接排版
    split.dart              # 切图
    big_image.dart          # 超大图缩小预览、后台全分辨率切图
    export.dart             # 导出：分块渲染、空白检查、社交媒体 JPEG、取消
    app_log.dart            # 错误日志
    shot_info.dart          # 拍摄参数与胶卷预设
    exif_caption.dart       # 从 EXIF 读取拍摄参数
    brand_style.dart        # 相机 / 胶卷品牌字标样式
    logo_store.dart         # 用户导入的品牌 Logo
    tiff_reader.dart        # 自写 TIFF 读取器（16 位 / 浮点 / 分块等）
    tiff_decode.dart        # TIFF 解码入口
    photo_item.dart         # 候选区照片
    settings.dart           # 本地设置
  ui/
    editor_page.dart        # 主编辑页（印框 / 拼图 / 切图）
    photo_tray.dart         # 候选区
    shot_info_panel.dart    # 拍摄参数面板与预设
    caption_lines_editor.dart # 参数分行排版编辑
    color_field.dart        # 颜色选择
assets/fonts/               # 内置开源字体（SIL OFL）
scripts/build-windows.ps1   # 本地编译脚本
test/                       # 单元测试（含 16 位 TIFF 样本）
```

架构核心：印框、拼图、比例裁切 / 填充都只是在改写同一份“版面配置”（`LayoutSpec`），
由同一个渲染器输出屏幕预览和原分辨率成品。

## 字体许可

`assets/fonts/` 中的字体均为开源字体，遵循 SIL Open Font License，许可文本见同目录下的 `OFL-*.txt`。
品牌字标只是用开源字体模拟风格，不是官方商标。
