#!/bin/bash
# Check both slices of the packaged executable, frameworks and Qt plugins.
set -euo pipefail
contents="$1/Contents"
[[ "$(plutil -extract LSMinimumSystemVersion raw "$contents/Info.plist")" == 12.0.0 ]]
test -f "$contents/MacOS/Moonlight"
test -f "$contents/Frameworks/libSDL3.dylib"
find "$contents" -type f \( -path '*/MacOS/*' -o -perm -111 -o -name '*.dylib' -o -path '*.framework/Versions/*' \) -print0 |
while IFS= read -r -d '' binary; do
  kind=$(file -b "$binary")
  [[ "$kind" == *Mach-O* ]] || continue
  lipo "$binary" -verify_arch arm64 x86_64
  otool -arch all -l "$binary" | awk -v path="$binary" '
    $1 == "cmd" { cmd = $2 }
    (cmd == "LC_BUILD_VERSION" && $1 == "minos") ||
    (cmd == "LC_VERSION_MIN_MACOSX" && $1 == "version") {
      count++
      split($2, v, /[.]/)
      if (v[1] < 1 || v[1] > 12 || (v[1] == 12 && (v[2] + 0 || v[3] + 0))) {
        print path " requires macOS " $2 > "/dev/stderr"
        failed = 1
      }
    }
    END {
      if (count != 2) print "Missing deployment targets in " path > "/dev/stderr"
      exit (failed || count != 2)
    }'
done
