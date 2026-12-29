#!/usr/bin/env bash
set -eu
(set -o pipefail) 2>/dev/null && set -o pipefail

REPO="acshameless/JadeBamboo"
APP_NAME="JadeBamboo.app"
INSTALL_DIR="/Applications"
MIN_FREE_KB=102400 # 100 MB safety margin

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Error: JadeBamboo's macOS installer only supports macOS 14.0+." >&2
  echo "For Windows 10/11, download JadeBamboo-Windows-x64.zip from https://github.com/${REPO}/releases/latest" >&2
  exit 1
fi

ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
  echo "Notice: Prebuilt releases target Apple Silicon (arm64). On Intel Macs, build from source with 'make install'." >&2
  exit 1
fi

# Pre-flight disk space check (I3-RES-P1-01)
AVAIL_KB="$(df -k "$INSTALL_DIR" | awk 'NR==2 {print $4}')"
if [ -n "$AVAIL_KB" ] && [ "$AVAIL_KB" -lt "$MIN_FREE_KB" ]; then
  echo "Error: Insufficient free disk space in ${INSTALL_DIR} (${AVAIL_KB} KB available; at least ${MIN_FREE_KB} KB required)." >&2
  exit 1
fi

# Resolve target tag via zero-API-quota /releases/latest redirect (or explicit version arg / env)
REQUESTED_TAG="${1:-${JADEBAMBOO_VERSION:-}}"
if [ -n "$REQUESTED_TAG" ]; then
  TAG="$REQUESTED_TAG"
else
  echo "Resolving latest JadeBamboo release from github.com/${REPO}..."
  EFFECTIVE_URL="$(curl -fsSLI --connect-timeout 15 --max-time 30 -o /dev/null -w '%{url_effective}' "https://github.com/${REPO}/releases/latest" || true)"
  TAG="$(printf '%s' "$EFFECTIVE_URL" | sed -n 's#^https://github\.com/'"${REPO}"'/releases/tag/\([^/?#]*\).*$#\1#p')"
  if [ -z "$TAG" ]; then
    # Fallback to GitHub Releases JSON API if redirect could not be parsed
    RELEASE_JSON="$(curl -fsSL --connect-timeout 15 --max-time 30 "https://api.github.com/repos/${REPO}/releases/latest")"
    TAG="$(printf '%s' "$RELEASE_JSON" | grep -Eo '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -n 1 | sed -E 's/.*"([^"]+)"$/\1/' || true)"
  fi
fi

if ! printf '%s' "$TAG" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+([-.+][0-9A-Za-z.-]+)?$'; then
  echo "Error: Could not resolve a valid release tag (got '${TAG:-empty}')." >&2
  exit 1
fi

SAFE_VER="$(printf '%s' "${TAG#v}" | tr '+' '.')"
ZIP_NAME="JadeBamboo-v${SAFE_VER}-macOS-arm64.zip"
BASE_URL="https://github.com/${REPO}/releases/download/${TAG}"
ZIP_URL="${BASE_URL}/${ZIP_NAME}"
SUMS_URL="${BASE_URL}/SHA256SUMS.txt"

# Anchor URL validation strictly to the official GitHub repository (SEC-P2-04)
URL_GUARD="^https://github\.com/${REPO}/releases/download/[^/]+/[A-Za-z0-9._-]+$"
if ! printf '%s' "$ZIP_URL" | grep -Eq "$URL_GUARD" || ! printf '%s' "$SUMS_URL" | grep -Eq "$URL_GUARD"; then
  echo "Error: Refusing unexpected download URL." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

ZIP_FILE="${TMP_DIR}/${ZIP_NAME}"
echo "Downloading ${ZIP_NAME} (${TAG})..."
curl -fsSL --connect-timeout 15 --max-time 180 "$ZIP_URL" -o "$ZIP_FILE"

echo "Verifying SHA-256 checksum (fail-closed)..."
curl -fsSL --connect-timeout 15 --max-time 30 "$SUMS_URL" -o "${TMP_DIR}/SHA256SUMS.txt"
SUM_LINE="$(grep -F "  ${ZIP_NAME}" "${TMP_DIR}/SHA256SUMS.txt" || grep -F " ${ZIP_NAME}" "${TMP_DIR}/SHA256SUMS.txt" || true)"
if [ -z "$SUM_LINE" ]; then
  echo "Error: ${ZIP_NAME} entry missing from SHA256SUMS.txt — refusing unverified installation." >&2
  exit 1
fi
(cd "$TMP_DIR" && printf '%s\n' "$SUM_LINE" | shasum -a 256 -c -)

echo "Extracting ${APP_NAME}..."
ditto -x -k "$ZIP_FILE" "${TMP_DIR}/extracted"

APP_SRC="$(find "${TMP_DIR}/extracted" -maxdepth 2 \( -name "${APP_NAME}" -o -name "VoiceInput.app" \) -type d | head -n 1 || true)"
if [ -z "$APP_SRC" ]; then
  echo "Error: ${APP_NAME} not found inside archive." >&2
  exit 1
fi

echo "Verifying ad-hoc bundle integrity (codesign --verify)..."
codesign --verify --deep --strict "$APP_SRC"

# Atomic staged installation swap with rollback on failure (I2-REL-P2-04)
STAGED_APP="${INSTALL_DIR}/.${APP_NAME}.new.$$"
BACKUP_APP="${INSTALL_DIR}/.${APP_NAME}.prev.$$"
rm -rf "$STAGED_APP" "$BACKUP_APP"

cp -R "$APP_SRC" "$STAGED_APP"

pkill -x JadeBamboo 2>/dev/null || true
pkill -x VoiceInput 2>/dev/null || true
sleep 0.4

if [ -d "${INSTALL_DIR}/${APP_NAME}" ]; then
  mv "${INSTALL_DIR}/${APP_NAME}" "$BACKUP_APP"
fi

if mv "$STAGED_APP" "${INSTALL_DIR}/${APP_NAME}"; then
  rm -rf "$BACKUP_APP" "${INSTALL_DIR}/VoiceInput.app"
else
  echo "Error: Failed to install ${APP_NAME}; restoring previous version." >&2
  rm -rf "$STAGED_APP"
  if [ -d "$BACKUP_APP" ]; then
    mv "$BACKUP_APP" "${INSTALL_DIR}/${APP_NAME}" || true
  fi
  exit 1
fi

echo "Installed JadeBamboo ${TAG} to ${INSTALL_DIR}/${APP_NAME}."
echo "Note: Community builds are ad-hoc signed (not Apple-notarized). On first launch, right-click ${INSTALL_DIR}/${APP_NAME} -> Open, or allow it in System Settings -> Privacy & Security."
echo "After upgrading an ad-hoc build, if the hotkey does not respond, toggle JadeBamboo off/on in System Settings -> Privacy & Security -> Accessibility."
open "${INSTALL_DIR}/${APP_NAME}" || true
echo "Done! Check the JadeBamboo icon in your menu bar."
