#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
mkdir -p .build
shasum -a 256 --check films/SHA256SUMS
core=(Sources/{Pane,Appearance,Pigment,Style,Art,Curtain}.swift)
xcrun swiftc -O "${core[@]}" Sources/main.swift -o .build/WhaleCurtain
codesign --force --sign - .build/WhaleCurtain
codesign --verify --strict .build/WhaleCurtain
echo '构建完成 · .build/WhaleCurtain'
if [[ "${1:-}" == "--test" ]]; then
    for suite in HostSelection PreviewTransition Mini Popup Window Cross; do
        xcrun swiftc -O -D FIXTURE "${core[@]}" "Tests/$suite/main.swift" -o ".build/$suite"
        "$PWD/.build/$suite" | tee ".build/$suite.log"
    done
fi
if [[ "${1:-}" == "--preview" ]]; then
    mkdir -p .build/previews
    xcrun swiftc -O -D FIXTURE -D PREVIEW "${core[@]}" Tests/Preview/main.swift -o .build/Preview
    .build/Preview
fi
if [[ "${1:-}" == "--test" ]]; then
    xcrun swiftc -O -D FIXTURE -D PREVIEW "${core[@]}" Tests/WebMenu/main.swift -o .build/WebMenu
    .build/WebMenu | tee .build/WebMenu.log
    xcrun swiftc -O -D FIXTURE -D PREVIEW "${core[@]}" Tests/Opacity/main.swift -o .build/Opacity
    .build/Opacity | tee .build/Opacity.log
    xcrun swiftc -O -D FIXTURE -D PREVIEW "${core[@]}" Tests/OpacityDrag/main.swift -o .build/OpacityDrag
    .build/OpacityDrag | tee .build/OpacityDrag.log
fi
