#!/bin/bash
# Build the Nimicg tweak into a .deb package using Theos on Linux.
#
# Requirements:
#   - Theos checkout (default: /home/pixel/theos, override with $THEOS)
#   - iPhoneOS 9.x SDK (e.g. /home/pixel/theos/sdks/iPhoneOS9.3.sdk)
#
# Usage:
#   ./build.sh

set -e

cd "$(dirname "$0")"

make clean
make package

echo "Build finished. Package should be in the packages/ directory:"
ls -la packages/
