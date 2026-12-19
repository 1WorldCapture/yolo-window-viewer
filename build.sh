#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
stage="$(mktemp -d "$PWD/build/stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

# Resolve the exact leaf certificate, even when the keychain contains several teams.
certificate_sha1() {
    codesign -d --extract-certificates="$stage/$2-" "$1" 2>/dev/null
    shasum -a 1 "$stage/$2-0" | awk '{print toupper($1)}'
}

previous=build/WindowLens.app
reference=/Applications/WeChatLens.app
identity="${SIGN_IDENTITY:-}"
requirement=""
if [[ -d "$previous" ]]; then
    codesign --verify --strict "$previous"
    # The old ad hoc build has no certificate and must be migrated once.
    signature="$(codesign -dv "$previous" 2>&1)"
    if ! grep -Fxq 'Signature=adhoc' <<< "$signature"; then
        requirement="$(codesign -dr - "$previous" 2>&1 | sed -n 's/^designated => //p')"
        [[ -n "$requirement" ]] || { echo "无法读取原版 WindowLens 的签名要求" >&2; exit 1; }
        if [[ -z "$identity" ]]; then
            identity="$(certificate_sha1 "$previous" previous)"
        fi
    fi
fi

valid="$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2}')"
if [[ -z "$identity" && -d "$reference" ]]; then
    codesign --verify --strict -R='identifier "com.1worldcapture.WeChatLens" and anchor apple generic' "$reference"
    identity="$(certificate_sha1 "$reference" reference)"
elif [[ -z "$identity" && "$(echo "$valid" | grep -c .)" == 1 ]]; then
    identity="$valid"
fi
if [[ -z "$identity" ]] || ! grep -Fxq -- "$identity" <<< "$valid"; then
    echo "无法确定有效的 Apple Development 证书。请用 SIGN_IDENTITY 指定证书的 SHA-1 指纹。" >&2
    exit 1
fi

if [[ "${1:-}" != "--app-only" ]]; then
    uv sync --frozen
    ./scripts/download.sh
fi
swift build -c release
app="$stage/WindowLens.app"
iconset="$stage/WindowLens.iconset"
mkdir -p "$app/Contents/"{MacOS,Resources} "$iconset"
cp .build/release/WindowLens "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((size*scale))
        suffix=""
        if [[ $scale == 2 ]]; then suffix="@2x"; fi
        sips -s format png -z "$pixels" "$pixels" scripts/icon.svg \
            --out "$iconset/icon_${size}x${size}$suffix.png" >/dev/null
    done
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/WindowLens.icns"
codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict -R='identifier "com.1worldcapture.WindowLens" and anchor apple generic' "$app"
if [[ "$(certificate_sha1 "$app" new)" != "$identity" ]]; then
    echo "实际签名证书与选定的证书不匹配，已保留原版应用。" >&2
    exit 1
fi
if [[ -n "$requirement" ]]; then
    codesign --verify --strict -R="$requirement" "$app"
fi
if [[ -d "$previous" ]]; then mv "$previous" "$stage/previous.app"; fi
mv "$app" build/
echo "$PWD/build/WindowLens.app"
