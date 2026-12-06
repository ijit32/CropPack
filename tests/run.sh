#!/bin/sh
# Headless compositor checks. Usage: ./tests/run.sh
set -e

cd "$(dirname "$0")/.."
mkdir -p build/tests

valac --pkg gtk+-3.0 --pkg gdk-pixbuf-2.0 --target-glib=2.50 \
  -X -lm -X -Wno-incompatible-pointer-types \
  -o build/tests/compositor-test \
  tests/compositor-test.vala \
  src/CropBox.vala \
  src/Compositor.vala

exec ./build/tests/compositor-test
