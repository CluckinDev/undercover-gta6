#!/bin/sh
# Compiles the native module and puts the release archives in dist/.
set -eu
cd "$(dirname "$0")"
${CC:-cc} -shared -fPIC -O2 -s -Wall -Wextra -fvisibility=hidden undercover/src/undercover.c -o undercover/libundercover.so -lpthread
rm -rf dist
mkdir -p dist/pengvin
cp -r undercover dist/pengvin/
cp README.md LICENSE dist/pengvin/undercover/
if [ -d licenses ]; then cp -r licenses dist/pengvin/undercover/; fi
(cd dist/pengvin && zip -qrX ../undercover-0.5.18-pengvin.zip undercover)
mkdir -p dist/vise/scripts/undercover
cp -r undercover/scripts/. dist/vise/scripts/
cp README.md LICENSE dist/vise/scripts/undercover/
if [ -d licenses ]; then cp -r licenses dist/vise/scripts/undercover/; fi
(cd dist/vise && zip -qrX ../undercover-0.5.18-vise-scripts.zip scripts)
rm -rf dist/pengvin dist/vise
