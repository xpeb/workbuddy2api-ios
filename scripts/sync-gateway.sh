#!/usr/bin/env bash
# 同步 workbuddy2api-panel 上游源码到 gateway/ 目录。
#
# 用法:
#   bash scripts/sync-gateway.sh [REF] [REPO]
#     REF  上游分支 / tag / commit（默认 main）
#     REPO owner/name（默认 yreidev/workbuddy2api-panel）
#
# 行为:
#   - 下载 codeload tarball 解压，替换 gateway/ 中除本地新增文件以外的内容；
#   - 保留 cmd/server/ios_export.go（本项目的 c-archive 入口）与 gateway/UPSTREAM.txt；
#   - 自动剔除 *.test / 前端源码里的 node_modules（只拷构建所需文件，保持仓库干净）；
#   - 写回 UPSTREAM.txt（记录上游仓库、commit、appVersion、同步时间）。

set -euo pipefail

REF="${1:-main}"
REPO="${2:-yreidev/workbuddy2api-panel}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GW="$ROOT/gateway"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> 下载 $REPO @ $REF"
curl -fsSL --retry 3 -o "$TMP/src.tar.gz" "https://codeload.github.com/$REPO/tar.gz/$REF"
mkdir -p "$TMP/src"
tar -xzf "$TMP/src.tar.gz" -C "$TMP/src" --strip-components=1

SRC="$TMP/src"

# 解析真实 commit SHA（用于可追溯）
COMMIT="$(curl -fsSL "https://api.github.com/repos/$REPO/commits/$REF" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("sha","unknown"))' 2>/dev/null || echo "$REF")"

# 1) 备份本地新增的 c-archive 入口
BACKUP_EXPORT="$TMP/ios_export.go"
if [ -f "$GW/cmd/server/ios_export.go" ]; then
  cp "$GW/cmd/server/ios_export.go" "$BACKUP_EXPORT"
fi

# 2) 清掉旧快照，拷入新快照（排除测试与本地构建产物）
rm -rf "$GW/cmd" "$GW/internal" "$GW/third_party" "$GW/web" "$GW/docs"
mkdir -p "$GW"

cp "$SRC/go.mod" "$SRC/go.sum" "$SRC/changelog.go" "$GW/"

cp -R "$SRC/cmd" "$GW/cmd"
cp -R "$SRC/internal" "$GW/internal"
cp -R "$SRC/third_party" "$GW/third_party"
mkdir -p "$GW/docs"
cp "$SRC/docs/CHANGELOG.md" "$GW/docs/CHANGELOG.md"

# web 只拷前端源码与配置（不拷 node_modules / dist）
mkdir -p "$GW/web"
for item in eslint.config.ts index.html package-lock.json package.json public src tsconfig.app.json tsconfig.json tsconfig.node.json vite.config.ts; do
  if [ -e "$SRC/web/$item" ]; then
    cp -R "$SRC/web/$item" "$GW/web/"
  fi
done

# 删除测试文件（减小仓库体积；网关自身测试在上游跑）
find "$GW" -name '*_test.go' -type f -delete

# 3) 放回本地 c-archive 入口
if [ -f "$BACKUP_EXPORT" ]; then
  cp "$BACKUP_EXPORT" "$GW/cmd/server/ios_export.go"
fi

# 4) 提取上游 appVersion
APPVER="$(grep -m1 'const appVersion =' "$GW/cmd/server/main.go" | sed -E 's/.*"([^"]+)".*/\1/')"

cat > "$GW/UPSTREAM.txt" <<EOF
上游仓库: https://github.com/$REPO
上游 commit: $COMMIT
上游 ref（本次同步输入）: $REF
网关 appVersion: $APPVER
同步时间（UTC）: $(date -u +%Y-%m-%dT%H:%M:%SZ)
说明: gateway/ 是该仓库的源码快照（cmd/ internal/ third_party/ web/ docs/CHANGELOG.md go.mod go.sum changelog.go，已去除 *_test.go）。
本地对上游唯一的改动: 新增 cmd/server/ios_export.go（c-archive 入口，导出 WbStart/WbStop/WbStatus/WbVersion/WbFree）。
同步上游请运行 scripts/sync-gateway.sh [ref]（或在 GitHub Actions 手动运行 sync-gateway 工作流），脚本会自动保留 ios_export.go。
EOF

echo "==> 完成：上游 $COMMIT (appVersion=$APPVER)"
