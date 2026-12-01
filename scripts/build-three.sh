#!/bin/sh
# Builds vendor/three.bundle.min.js: three.js and the add-ons the 3D viewer uses, as one classic script
# (window.THREE), so the app needs no network and no ES modules. Needs node and npm.
#   scripts/build-three.sh [VERSION]      default: the version below
set -eu
cd "$(dirname "$0")/.."
VERSION="${1:-0.187.0}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp vendor/three.entry.js "$TMP/entry.js"
(cd "$TMP" && npm init -y >/dev/null && npm i "three@$VERSION" esbuild >/dev/null 2>&1 &&
  npx esbuild entry.js --bundle --minify --format=iife --legal-comments=inline --outfile=three.bundle.min.js)
cp "$TMP/three.bundle.min.js" vendor/three.bundle.min.js
echo "wrote vendor/three.bundle.min.js (three $VERSION). Now run scripts/gen-vendor.py"
