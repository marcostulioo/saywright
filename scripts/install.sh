#!/bin/zsh
# Installs Saywright from source: models, signing certificate, app in ~/Applications.
set -e
cd "${0:a:h}/.."
[[ $(uname -m) == arm64 ]] || { echo "Saywright needs Apple Silicon." >&2; exit 1; }
# The app looks in the same two places, because it does not get the PATH of your shell.
[[ -x /opt/homebrew/bin/whisper-server || -x /usr/local/bin/whisper-server ]] || {
  echo "whisper-server is not in /opt/homebrew/bin or /usr/local/bin. Install it with: brew install whisper.cpp" >&2; exit 1; }
scripts/setup-models.sh
scripts/make-signing-identity.sh
scripts/build-app.sh
osascript -e 'if application id "io.github.marcostulioo.saywright" is running then tell application id "io.github.marcostulioo.saywright" to quit' 2>/dev/null || true
running() { pgrep -f 'Saywright.app/Contents/MacOS/Saywright' >/dev/null; }
for _ in {1..50}; do running || break; sleep 0.1; done
if running; then echo "Saywright is still running. Quit it from the menu bar and run this again." >&2; exit 1; fi
mkdir -p ~/Applications
rm -rf ~/Applications/Saywright.app
cp -R build/Saywright.app ~/Applications/
open ~/Applications/Saywright.app
echo "Saywright is in the menu bar. macOS will ask for the Microphone, Accessibility and, on the first Dictation, Ghostty."
