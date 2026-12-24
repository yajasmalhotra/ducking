#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
# Only the temporary copy gets the timing driver and a reduced-motion
# override. The production keyboard never runs scripted taps.
app="$out/PreviewProbe.app"
mkdir -p "$app"
sed -e '/let s = String(row\[x\])/a\
                let _ = FaceTrace.label()
' -e '/\.position(x:(Double(x)/i\
                    .onGeometryChange(for:CGRect.self) { $0.frame(in:.global) } action: { FaceTrace.frames[y*10+x] = $0 }
' -e '/^        GeometryReader { bounds in/a\
            let _ = FaceTrace.board()
' -e '/^        \.frame(width:10\*w,height:3\*h)$/a\
        .task { if !PreviewProbe.panels { await exercise(w,h) } }
' -e '/^        \.onChange(of:typing.field)/i\
        .task { if PreviewProbe.panels { await exercisePanels() } }
' -e '/^        tile(" ",fill:spaceDown/a\
            .onGeometryChange(for:CGRect.self) { $0.frame(in:.global) } action: { PanelTrace.record($0) }
' -e '/^private struct PanelEntrance:/,/^}/s/@Environment(.*accessibilityReduceMotion) private var reduceMotion/let reduceMotion = CommandLine.arguments.contains("--reduce")/' \
    -e 's/released:bubble.released,reduceMotion:reduceMotion/released:bubble.released,reduceMotion:reduceMotion || CommandLine.arguments.contains("--reduce")/' "${1:-Shared/Board.swift}" > "$out/BoardProbe.swift"
printf '\n' >> "$out/BoardProbe.swift"
cat Benchmarks/Human/PreviewProbe.swift >> "$out/BoardProbe.swift"
grep -q 'let _ = FaceTrace.label()' "$out/BoardProbe.swift"
grep -q 'FaceTrace.frames' "$out/BoardProbe.swift"
grep -q 'let _ = FaceTrace.board()' "$out/BoardProbe.swift"
grep -q 'await exercisePanels()' "$out/BoardProbe.swift"
grep -q 'PanelTrace.record' "$out/BoardProbe.swift"
grep -q 'await exercise(w,h)' "$out/BoardProbe.swift"
grep -q '"--reduce"' "$out/BoardProbe.swift"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>PreviewProbe</string>
<key>CFBundleIdentifier</key><string>local.ducking.PreviewProbe</string>
<key>CFBundleExecutable</key><string>PreviewProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>MinimumOSVersion</key><string>26.0</string>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios26.0-simulator -j 2 -parse-as-library Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Shared/GIFs.swift "$out/BoardProbe.swift" -o "$app/PreviewProbe" > "$out/harness.log" 2>&1 || { grep -A3 'error:' "$out/harness.log"|head -15;exit 1; }
codesign --force --sign - "$app"
echo "$app"
