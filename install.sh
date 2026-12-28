#!/usr/bin/env bash
set -euo pipefail

REPO="acshameless/JadeBamboo"
APP_NAME="JadeBamboo.app"
INSTALL_DIR="/Applications"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Error: JadeBamboo only supports macOS 14.0+." >&2
  exit 1
fi

ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
  echo "Notice: Prebuilt releases target Apple Silicon (arm64). On Intel Macs, build from source with 'make install'." >&2
  exit 1
fi

echo "Fetching latest JadeBamboo release from github.com/${REPO}..."
RELEASE_JSON="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest")"

ZIP_URL="$(echo "$RELEASE_JSON" | grep -Eo 'https://[^"]+macOS-arm64\.zip' | head -n 1 || true)"
SUMS_URL="$(echo "$RELEASE_JSON" | grep -Eo 'https://[^"]+SHA256SUMS\.txt' | head -n 1 || true)"

if [ -z "$ZIP_URL" ]; then
  echo "Error: Could not find macOS-arm64.zip asset in the latest release." >&2
  exit 1
fi

if [ -z "$SUMS_URL" ]; then
  echo "Error: Release is missing SHA256SUMS.txt — refusing unverified installation (fail-closed)." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

ZIP_FILE="${TMP_DIR}/$(basename "$ZIP_URL")"
echo "Downloading $(basename "$ZIP_URL")..."
curl -fsSL --connect-timeout 15 --max-time 120 "$ZIP_URL" -o "$ZIP_FILE"

echo "Verifying SHA-256 checksum..."
curl -fsSL --connect-timeout 15 --max-time 30 "$SUMS_URL" -o "${TMP_DIR}/SHA256SUMS.txt"
(cd "$TMP_DIR" && grep -F "$(basename "$ZIP_URL")" SHA256SUMS.txt | shasum -a 256 -c -)

echo "Extracting ${APP_NAME}..."
ditto -x -k "$ZIP_FILE" "${TMP_DIR}/extracted"

APP_SRC="$(find "${TMP_DIR}/extracted" -maxdepth 2 \( -name "${APP_NAME}" -o -name "VoiceInput.app" \) -type d | head -n 1 || true)"
if [ -z "$APP_SRC" ]; then
  echo "Error: ${APP_NAME} not found inside archive." >&2
  exit 1
fi

echo "Verifying bundle code signature..."
codesign --verify --deep --strict "$APP_SRC"

pkill -x JadeBamboo 2>/dev/null || true
pkill -x VoiceInput 2>/dev/null || true
rm -rf "${INSTALL_DIR}/${APP_NAME}" "${INSTALL_DIR}/VoiceInput.app"
cp -R "$APP_SRC" "${INSTALL_DIR}/${APP_NAME}"

echo "Installed to ${INSTALL_DIR}/${APP_NAME}."
echo "Note: Community builds are ad-hoc signed. On first launch, right-click ${INSTALL_DIR}/${APP_NAME} -> Open (or approve in System Settings -> Privacy & Security)."
open "${INSTALL_DIR}/${APP_NAME}" || true
echo "Done! Check the JadeBamboo icon in your menu bar."
