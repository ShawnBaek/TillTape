#!/bin/bash
# Prints how much TillTape adds to an app, and how much a package download takes.
# Links a small program with and without the library, optimized for size and stripped.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Sources/Empty" "$work/Sources/Scanner"

cat > "$work/Package.swift" <<SWIFT
// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "Size",
    platforms: [.macOS("27.0")],
    dependencies: [.package(name: "TillTape", path: "$root")],
    targets: [
        .executableTarget(name: "Empty"),
        .executableTarget(
            name: "Scanner",
            dependencies: [
                .product(name: "TillTape", package: "TillTape"),
                .product(name: "TillTapeUI", package: "TillTape"),
            ]
        ),
    ]
)
SWIFT
echo 'print("empty")' > "$work/Sources/Empty/main.swift"
cat > "$work/Sources/Scanner/main.swift" <<'SWIFT'
import CoreGraphics
import SwiftUI
import TillTape
import TillTapeUI

func scan(_ image: CGImage) async throws {
    for try await update in ReceiptAnalyzer().streamReceipt(from: image) { print(update) }
}
@MainActor func chooser(_ image: Image) -> some View {
    ReceiptLineSelector(photo: image, lines: [], selection: .constant(ReceiptLineSelection()))
}
print("scanner", scan, chooser)
SWIFT

swift build --package-path "$work" -c release -Xswiftc -Osize -Xlinker -dead_strip >"$work/log" 2>&1 \
    || { grep "error:" "$work/log" >&2; exit 1; }
products="$(swift build --package-path "$work" -c release --show-bin-path)"
for name in Empty Scanner; do
    cp "$products/$name" "$work/$name.stripped"
    strip -rSTx "$work/$name.stripped"
done
bytes() { stat -f %z "$1"; }
code=$(($(bytes "$work/Scanner.stripped") - $(bytes "$work/Empty.stripped")))
rules=$(find "$root/Sources/TillTape/Resources" -type f -exec stat -f %z {} + | awk '{ total += $1 } END { print total }')
download=$(find "$root" -type f -not -path '*/.build/*' -not -path '*/.git/*' -exec stat -f %z {} + | awk '{ total += $1 } END { print total }')
echo "added to an app: $(((code + rules) / 1024)) KB (code $((code / 1024)) KB, rules $((rules / 1024)) KB)"
echo "package files: $((download / 1024)) KB, without Git history"
