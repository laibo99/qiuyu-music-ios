#!/usr/bin/env bash
# 秋雨音乐 iOS 构建脚本（可在 Mac 本地或 CI 中运行）
# 用法：
#   ./scripts/ios-build.sh simulator   # 编译模拟器包（无需 Apple 开发者账号）
#   ./scripts/ios-build.sh release     # 归档并导出签名 IPA（需已导入证书与描述文件）
set -euo pipefail

MODE="${1:-simulator}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export NO_FLIPPER=1
export CI="${CI:-true}"

echo "==> [秋雨音乐] iOS 构建模式: $MODE"
cd "$ROOT"

echo "==> 安装 Node 依赖"
npm install --legacy-peer-deps --no-audit --no-fund

echo "==> 安装 CocoaPods"
cd "$ROOT/ios"
pod install --repo-update

if [ "$MODE" = "simulator" ]; then
  echo "==> 编译 iOS Simulator"
  xcodebuild -workspace QiuyuMusic.xcworkspace \
    -scheme QiuyuMusic -configuration Debug -sdk iphonesimulator \
    -derivedDataPath "$ROOT/build/DerivedData" \
    CODE_SIGNING_ALLOWED=NO build
  mkdir -p "$ROOT/build/output"
  (cd "$ROOT/build/DerivedData/Build/Products/Debug-iphonesimulator" && \
    zip -rq "$ROOT/build/output/QiuyuMusic-simulator.zip" QiuyuMusic.app)
  echo "==> 完成: $ROOT/build/output/QiuyuMusic-simulator.zip"
elif [ "$MODE" = "release" ]; then
  echo "==> 归档 Release"
  mkdir -p "$ROOT/build/output"
  xcodebuild -workspace QiuyuMusic.xcworkspace \
    -scheme QiuyuMusic -configuration Release -sdk iphoneos \
    -archivePath "$ROOT/build/QiuyuMusic.xcarchive" archive
  if [ -f "$ROOT/ios/ExportOptions.plist" ]; then
    xcodebuild -exportArchive -archivePath "$ROOT/build/QiuyuMusic.xcarchive" \
      -exportOptionsPlist "$ROOT/ios/ExportOptions.plist" \
      -exportPath "$ROOT/build/output"
    echo "==> 完成: $ROOT/build/output/QiuyuMusic.ipa"
  else
    echo "==> 归档完成: $ROOT/build/QiuyuMusic.xcarchive（在 Xcode 中导出 IPA）"
  fi
else
  echo "未知模式: $MODE（应为 simulator 或 release）" >&2
  exit 1
fi
