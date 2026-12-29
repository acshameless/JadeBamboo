#!/usr/bin/env bash
set -eu

PURGE=0
if [ "${1:-}" = "--purge" ]; then
  PURGE=1
fi

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Error: uninstall.sh is for macOS. On Windows, close JadeBamboo from the system tray and delete JadeBamboo.exe and %LOCALAPPDATA%\\JadeBamboo." >&2
  exit 1
fi

echo "Stopping JadeBamboo..."
pkill -x JadeBamboo 2>/dev/null || true
pkill -x VoiceInput 2>/dev/null || true
sleep 0.3

if [ -d "/Applications/JadeBamboo.app" ]; then
  rm -rf "/Applications/JadeBamboo.app"
  echo "Removed /Applications/JadeBamboo.app"
fi
if [ -d "/Applications/VoiceInput.app" ]; then
  rm -rf "/Applications/VoiceInput.app"
  echo "Removed legacy /Applications/VoiceInput.app"
fi

if [ "$PURGE" -eq 1 ]; then
  echo "Purging local preferences, history, models, and Keychain secrets..."
  rm -rf "$HOME/Library/Application Support/VoiceInput"
  rm -f "$HOME/Library/Preferences/com.voiceinput.app.plist"
  defaults delete com.voiceinput.app 2>/dev/null || true
  security delete-generic-password -s com.voiceinput.app -a VoiceInput.asrAPIKey 2>/dev/null || true
  security delete-generic-password -s com.voiceinput.app -a VoiceInput.llmAPIKey 2>/dev/null || true
  tccutil reset Accessibility com.voiceinput.app 2>/dev/null || true
  echo "All local JadeBamboo data and permissions have been purged."
else
  echo "Application removed. Local preferences & downloaded models in '~/Library/Application Support/VoiceInput' were preserved."
  echo "Run 'bash uninstall.sh --purge' to also delete local history, models, preferences, and Keychain keys."
fi
