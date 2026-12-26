#!/bin/zsh
# Installs Saywright from source: models, signing certificate, app in ~/Applications.
set -e
cd "${0:a:h}/.."
[[ $(uname -m) == arm64 ]] || { echo "Saywright needs Apple Silicon." >&2; exit 1; }
whence -p whisper-server >/dev/null || { echo "Install whisper.cpp first: brew install whisper.cpp" >&2; exit 1; }
scripts/setup-models.sh
scripts/make-signing-identity.sh
scripts/build-app.sh
osascript -e 'if application id "io.github.marcostulioo.saywright" is running then tell application id "io.github.marcostulioo.saywright" to quit' 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/Saywright.app
cp -R build/Saywright.app ~/Applications/
open ~/Applications/Saywright.app
echo "Saywright is in the menu bar. macOS will ask for the Microphone, Accessibility and, on the first Dictation, Ghostty."
