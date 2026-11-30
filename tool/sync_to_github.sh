#!/bin/sh
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 YOYOFeelings
#
# 一键全量同步：把 CNB 上的代码 + 版本清单 + 公告 + Release + 安装包
# 全部同步到 GitHub 镜像仓库。由 CNB 流水线（push / api_trigger）调用，
# 令牌从密钥仓库 YOYOFeelings/key 注入（GITHUB_TOKEN 或 env_GITHUB_TOKEN）。
#
# 用法：
#   sh tool/sync_to_github.sh              # 同步正式版（version.json）
#   sh tool/sync_to_github.sh beta-version.json   # 同步测试版清单
#
# 设计要点：
#   - 只改 GitHub，不动 CNB；CNB 是唯一维护源。
#   - Release 按 tag 幂等创建，同名安装包先删再传，重复同步不会产生重复资产。
#   - 令牌绝 undefined 不入日志，只打印长度。

set -e

MANIFEST="${1:-version.json}"
OWNER=YOYOFeelings
REPO=deepseek-assistant
GH="https://api.github.com/repos/$OWNER/$REPO"

# ---- 读取令牌（兼容密钥仓库两种写法）----
TOKEN=""
for name in GITHUB_TOKEN env_GITHUB_TOKEN; do
  v=$(printenv "$name" 2>/dev/null || true)
  if [ -n "$v" ]; then
    echo "检测到令牌变量 $name (长度 ${#v})"
    TOKEN="$v"
    break
  fi
done
if [ -z "$TOKEN" ]; then
  echo "未检测到 GITHUB_TOKEN，跳过同步。"
  exit 0
fi
AUTH="Authorization: token $TOKEN"

# ---- 依赖 ----
if command -v apk >/dev/null 2>&1; then
  apk add --no-cache git curl jq sed >/dev/null 2>&1 || true
fi

# ---- 1) 代码同步（README 换成 GitHub 版下载链接）----
git config --global user.name "${GIT_COMMITTER_NAME:-CNB Sync}"
git config --global user.email "${GIT_COMMITTER_EMAIL:-sync@cnb.local}"
sed -i \
  -e 's#https://cnb\.cool/YOYOFeelings/deepseek-assistant/-/releases#https://github.com/YOYOFeelings/deepseek-assistant/releases#g' \
  README.md README.en.md 2>/dev/null || true
if ! git diff --quiet -- README.md README.en.md 2>/dev/null; then
  git add README.md README.en.md
  git commit -m "docs: 同步 README 为 GitHub 平台版本"
else
  echo "README 无平台差异，无需额外提交。"
fi
git push "https://x-access-token:${TOKEN}@github.com/$OWNER/$REPO.git" HEAD:main --force

# ---- 2) 读取版本清单 ----
TAG=$(jq -r '.tag_name' "$MANIFEST")
APK_NAME=$(jq -r '.assets[0].name' "$MANIFEST")
APK_URL=$(jq -r '.assets[0].browser_download_url' "$MANIFEST")
BODY=$(jq -r '.body' "$MANIFEST")
PRERELEASE=$(jq -r '.prerelease // false' "$MANIFEST")
echo "同步版本 $TAG · 安装包 $APK_NAME"

# ---- 3) 从 CNB 下载安装包（CNB Release 可匿名下载）----
TMP_APK="/tmp/$APK_NAME"
curl -fsSL "$APK_URL" -o "$TMP_APK"
echo "安装包下载完成：$(wc -c < "$TMP_APK") 字节"

# ---- 4) 创建或复用 GitHub Release（按 tag 幂等）----
REL_JSON=$(curl -fsSL -H "$AUTH" "$GH/releases/tags/$TAG" 2>/dev/null || echo "")
if [ -z "$REL_JSON" ] || [ "$REL_JSON" = "null" ]; then
  PAYLOAD=$(jq -n \
    --arg tag "$TAG" \
    --arg name "$TAG" \
    --arg body "$BODY" \
    --argjson pre "$PRERELEASE" \
    '{tag_name:$tag, name:$name, body:$body, prerelease:$pre, draft:false}')
  REL_JSON=$(curl -fsSL -X POST -H "$AUTH" -H "Content-Type: application/json" \
    -d "$PAYLOAD" "$GH/releases")
fi
RELEASE_ID=$(echo "$REL_JSON" | jq -r '.id')
echo "Release ID: $RELEASE_ID"

# ---- 5) 同名安装包先删再传，保证幂等 ----
EXISTING_ID=$(curl -fsSL -H "$AUTH" "$GH/releases/$RELEASE_ID/assets" \
  | jq -r --arg n "$APK_NAME" '.[] | select(.name==$n) | .id' | head -n 1 || true)
if [ -n "$EXISTING_ID" ]; then
  curl -fsSL -X DELETE -H "$AUTH" "$GH/releases/assets/$EXISTING_ID" || true
  echo "已移除同名旧安装包"
fi
curl -fsSL -X POST -H "$AUTH" -H "Content-Type: application/octet-stream" \
  --data-binary @"$TMP_APK" \
  "https://uploads.github.com/repos/$OWNER/$REPO/releases/$RELEASE_ID/assets?name=$APK_NAME"
rm -f "$TMP_APK"

echo "同步完成：$TAG + $APK_NAME 已全部同步到 GitHub"
