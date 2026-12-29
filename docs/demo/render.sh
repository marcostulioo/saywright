#!/bin/zsh
# Draws docs/images/demo.gif from index.html. Needs Node 22 or later, Google Chrome (or CHROME=<path>) and gifsicle.
set -e
cd "${0:a:h}"
frames=$(mktemp -d)
trap 'rm -rf "$frames"' EXIT
node frames.mjs "$frames"
swift gif.swift "$frames" "$frames/demo.gif"
gifsicle -O3 --colors 128 --no-warnings "$frames/demo.gif" -o ../images/demo.gif
ls -lh ../images/demo.gif
