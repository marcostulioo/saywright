#!/bin/zsh
# Runs the tests. Without Xcode, Swift Testing lives in the Command Line Tools and has to be pointed at.
set -e
cd "${0:a:h}/.."
clt=/Library/Developer/CommandLineTools/Library/Developer
flags=()
if [[ $(xcode-select -p) == */CommandLineTools ]]; then
  flags=(-Xswiftc -F -Xswiftc $clt/Frameworks -Xlinker -F -Xlinker $clt/Frameworks
         -Xlinker -rpath -Xlinker $clt/Frameworks -Xlinker -rpath -Xlinker $clt/usr/lib)
fi
exec swift test $flags "$@"
