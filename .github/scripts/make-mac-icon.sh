#!/usr/bin/env bash
# 把 client/src-tauri/AppIcon.icon（Icon Composer 分层图标，浅色 / 深色双外观）
# 编译成 Assets.car，供 macOS 26+ 在浅色 / 深色 / 着色样式下渲染。
#
# 产物：client/src-tauri/mac-icon/Assets.car
#   - tauri.mac-icon.conf.json 的 bundle.macOS.files 把它拷进 .app/Contents/Resources/Assets.car
#     （这张表是「目标，相对 Contents」→「源，相对 src-tauri」；写反了打包会报 Assets.car does not exist）
#   - Info.plist 里 CFBundleIconName=AppIcon 指名用它
# 同时产出的 AppIcon.icns 只留作参考，不覆盖 icons/icon.icns（旧系统继续用高分辨率扁平图）。
#
# 只有装了 Xcode 的 macOS 机器才跑得起来（actool 在 macOS 上不自带），所以放在 CI 的 mac job 里。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="$ROOT/client/src-tauri/AppIcon.icon"
OUT="$ROOT/client/src-tauri/mac-icon"
PLIST="$OUT/assetcatalog_generated_info.plist"

# 目录名必须正好是 AppIcon.icon，否则 actool 什么都不写还照样返回 0
if [ ! -f "$SRC/icon.json" ]; then
  echo "找不到 $SRC/icon.json，图标源文件缺失" >&2
  exit 1
fi

mkdir -p "$OUT"
rm -f "$OUT/Assets.car" "$OUT/AppIcon.icns" "$PLIST"

echo "actool: $(xcrun --find actool)"
xcrun actool "$SRC" \
  --compile "$OUT" \
  --output-format human-readable-text --notices --warnings \
  --output-partial-info-plist "$PLIST" \
  --app-icon AppIcon --include-all-app-icons \
  --enable-on-demand-resources NO \
  --development-region en \
  --target-device mac \
  --minimum-deployment-target 26.0 \
  --platform macosx

rm -f "$PLIST"

if [ ! -s "$OUT/Assets.car" ]; then
  echo "actool 没有产出 Assets.car，图标会退回旧的 icon.icns" >&2
  exit 1
fi

ls -l "$OUT"
