#!/usr/bin/env bash
set -eu

PURGE=0
if [ "${1:-}" = "--purge" ]; then
  PURGE=1
fi

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Error: uninstall.sh is for macOS. On Windows, close Voice from the system tray and delete Voice.exe and %LOCALAPPDATA%\\Voice." >&2
  exit 1
fi

echo "Stopping Voice..."
pkill -x Voice 2>/dev/null || true
pkill -x VoiceInput 2>/dev/null || true
sleep 0.3

if [ -d "/Applications/Voice.app" ]; then
  rm -rf "/Applications/Voice.app"
  echo "Removed /Applications/Voice.app"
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
  echo "All local Voice data and permissions have been purged."
else
  echo "Application removed. Local preferences & downloaded models in '~/Library/Application Support/VoiceInput' were preserved."
  echo "Run 'bash uninstall.sh --purge' to also delete local history, models, preferences, and Keychain keys."
fi
