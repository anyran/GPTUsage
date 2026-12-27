#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
tag_pattern='^v[0-9]+\.[0-9]+(\.[0-9]+)?$'
if [[ ! "${RELEASE_TAG:-}" =~ $tag_pattern ]]; then
  print -u2 "Set RELEASE_TAG to a version such as v1.1 or v1.1.1"
  exit 2
fi

cd "${DIST_PATH:-$PROJECT_ROOT/dist}"
installer="GPT-Usage-${RELEASE_TAG#v}.dmg"
[[ -s "$installer" && ! -L "$installer" ]] || { print -u2 "Missing $installer"; exit 1; }
# Relative names allow shasum -c to work in the user's Downloads folder.
shasum -a 256 "$installer" > "$installer.sha256"
shasum -a 256 -c "$installer.sha256"

base="https://github.com/${GITHUB_REPOSITORY:-anyran/GPTUsage}/releases/download/$RELEASE_TAG"
highlights="$PROJECT_ROOT/docs/releases/$RELEASE_TAG.md"
{
  print -r -- "[下载 $installer]($base/$installer) · [SHA-256 校验文件]($base/$installer.sha256)"
  print
  print -r -- '适用于搭载 Apple 芯片的 Mac，要求 macOS 14 或更高版本。'
  print
  if [[ -s "$highlights" ]]; then
    cat "$highlights"
    print
  fi
  print -r -- '## 安装与校验'
  print
  print -r -- '打开 DMG，将 **GPT Usage** 拖入 **Applications**。启动后，点击菜单栏图标查看用量。'
  print
  print -r -- '应用使用 ad-hoc 本地签名，尚未使用 Developer ID 签名或通过 Apple 公证。macOS 可能会阻止首次启动。'
  print
  print -r -- '将 DMG 和校验文件下载到同一目录，在该目录运行以下命令。'
  print
  print -r -- '```sh'
  print -r -- "shasum -a 256 -c $installer.sha256"
  print -r -- '```'
} > release-notes.md
