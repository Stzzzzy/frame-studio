# 在本机编译 Windows 版（拉最新代码 → 生成 windows 目录（首次）→ 编译 → 打开输出文件夹）。
# 用法：powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
# 需要：Flutter SDK、Visual Studio（或 Build Tools）的"使用 C++ 的桌面开发"、Windows 开发人员模式。
$ErrorActionPreference = 'Stop'

# 这台电脑上 Flutter 装在 H:\dev\flutter、pub 缓存在 H:\dev\pub-cache；别的电脑用 PATH 里的 flutter。
if (Test-Path 'H:\dev\flutter\bin\flutter.bat') { $env:Path = "H:\dev\flutter\bin;$env:Path" }
if (-not $env:PUB_CACHE -and (Test-Path 'H:\dev')) { $env:PUB_CACHE = 'H:\dev\pub-cache' }

$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo

git pull

if (-not (Test-Path 'windows')) {
    $hadTest = Test-Path 'test\widget_test.dart'
    flutter create --platforms=windows,ios --project-name frame_studio .
    if (-not $hadTest) { Remove-Item 'test\widget_test.dart' -ErrorAction SilentlyContinue }
}

flutter pub get
flutter build windows --release

$out = Join-Path $repo 'build\windows\x64\runner\Release'
Write-Host ""
Write-Host "完成：$out\frame_studio.exe（拷到别的电脑要拷整个 Release 文件夹）"
explorer.exe $out
