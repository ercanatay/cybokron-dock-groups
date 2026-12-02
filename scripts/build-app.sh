#!/usr/bin/env bash
# Builds "Cybokron Dock Groups.app" with SwiftPM, without Xcode (the Command Line Tools suffice).
#
#   scripts/build-app.sh [debug|release]      → build/<configuration>/Cybokron Dock Groups.app
#   UNIVERSAL=1 scripts/build-app.sh release  → arm64 + x86_64 binary
#   CODESIGN_IDENTITY=<SHA-1> scripts/build-app.sh release
#                                             → signed with that Developer ID Application identity
#                                               (hardened runtime, secure timestamp) instead of ad hoc
#
# The Xcode project (project.yml / CybokronDockGroups.xcodeproj) is the primary build; this script
# mirrors its settings. Keep the version numbers below in sync with project.yml.
#
# With Xcode installed it also extracts the App Intents metadata (Contents/Resources/
# Metadata.appintents) through which Siri, Spotlight and the Shortcuts app find the app's actions,
# as Xcode's ExtractAppIntentsMetadata step does. The Command Line Tools lack that tool; their
# builds work, just without the actions in Shortcuts.
set -euo pipefail

CONFIGURATION="${1:-debug}"
case "$CONFIGURATION" in
    debug | release) ;;
    *) echo "usage: $0 [debug|release]" >&2; exit 64 ;;
esac

APP_NAME="Cybokron Dock Groups"
BUNDLE_ID="com.cybokron.dockgroups"
MARKETING_VERSION="0.23.0"
# CFBundleVersion: major * 10000 + minor * 100 + patch of MARKETING_VERSION (0.23.0 → 2300; scripts/check-version.sh).
BUILD_NUMBER="2300"
MINIMUM_MACOS="14.0"
PRODUCT="CybokronDockGroups"
CLI_PRODUCT="CybokronDockGroupsCLI"
CLI_NAME="cybokrondockgroups"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source scripts/swiftpm-env.sh

APP="$ROOT/build/$CONFIGURATION/$APP_NAME.app"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

BUILD_ARGS=(-c "$CONFIGURATION" ${SWIFTPM_FLAGS[@]+"${SWIFTPM_FLAGS[@]}"})
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi
APPINTENTS_PROCESSOR="$(xcrun --find appintentsmetadataprocessor 2>/dev/null || true)"
# Xcode 26 supports const gathering through the frontend; the direct driver spelling arrived
# later. Probe the same compatible flags that the SwiftPM build will use.
swiftc_supports_const_gather() {
    local dir ok=1
    dir="$(mktemp -d)"
    printf 'import Foundation\nfunc probe() {}\n' > "$dir/probe.swift"
    xcrun swiftc -c "$dir/probe.swift" -o "$dir/probe.o" -emit-const-values \
        -Xfrontend -const-gather-protocols-file -Xfrontend "$ROOT/scripts/appintents-const-protocols.json" \
        >/dev/null 2>&1 || ok=0
    rm -rf "$dir"
    [[ "$ok" == 1 ]]
}
APPINTENTS_ENABLED=0
if [[ -n "$APPINTENTS_PROCESSOR" ]]; then
    if swiftc_supports_const_gather; then
        APPINTENTS_ENABLED=1
        # The compiler writes the constant values the metadata is extracted from (a .swiftconstvalues
        # file per source file). The protocol list's path must stay the same between builds, or
        # every build would recompile everything.
        BUILD_ARGS+=(-Xswiftc -emit-const-values -Xswiftc -Xfrontend
            -Xswiftc -const-gather-protocols-file -Xswiftc -Xfrontend
            -Xswiftc "$ROOT/scripts/appintents-const-protocols.json")
    else
        echo "error: compiler does not support App Intents constant gathering; select a compatible Xcode toolchain." >&2
        exit 1
    fi
fi
BIN_DIRECTORY="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
BINARY="$BIN_DIRECTORY/$PRODUCT"
# Build the app last so metadata extraction uses its current const sidecars.
swift build --product "$CLI_PRODUCT" "${BUILD_ARGS[@]}"
swift build --product "$PRODUCT" "${BUILD_ARGS[@]}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/$APP_NAME"
CLI="$APP/Contents/MacOS/$CLI_NAME"
cp "$BIN_DIRECTORY/$CLI_PRODUCT" "$CLI"

PLIST="$APP/Contents/Info.plist"
cp Resources/Info.plist "$PLIST"
plutil -replace CFBundleExecutable -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$PLIST"
plutil -replace CFBundleName -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleShortVersionString -string "$MARKETING_VERSION" "$PLIST"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$PLIST"
plutil -replace LSMinimumSystemVersion -string "$MINIMUM_MACOS" "$PLIST"
if grep -q '\$(' "$PLIST"; then
    echo "error: unresolved build setting left in Info.plist" >&2
    exit 1
fi
plutil -lint "$PLIST" >/dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The asset catalog compiler needs Xcode; build the .icns from the catalog's PNGs instead.
ICONSET="$WORK_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
cp Resources/Assets.xcassets/AppIcon.appiconset/icon_*.png "$ICONSET/"
iconutil --convert icns --output "$APP/Contents/Resources/AppIcon.icns" "$ICONSET"

# The string tables, as Xcode's resources phase copies them: every Resources/<language>.lproj
# folder (en.lproj holds the English text; translations add folders of their own).
for lproj in Resources/*.lproj; do
    [[ -d "$lproj" ]] || continue
    cp -R "$lproj" "$APP/Contents/Resources/"
done
# The About panel's bundled book covers (Xcode's resources phase copies them flat as well).
for cover in Resources/About/*.webp; do
    [[ -f "$cover" ]] || continue
    cp "$cover" "$APP/Contents/Resources/"
done
if [[ ! -f "$APP/Contents/Resources/en.lproj/Localizable.strings" ]]; then
    echo "error: Resources/en.lproj/Localizable.strings is missing" >&2
    exit 1
fi
for table in "$APP"/Contents/Resources/*.lproj/*.strings; do
    plutil -lint "$table" >/dev/null
done

extract_app_intents_metadata() {
    local sources="$WORK_DIR/appintents-sources.txt" const_values="$WORK_DIR/appintents-constvalues.txt"
    local scratch="${SWIFTPM_SCRATCH_PATH:-$ROOT/.build}" marker="" file
    scratch="${scratch%/}"
    # SwiftPM's build systems name these files differently: one per source file ("X.swiftconstvalues"
    # next to the objects, or "X.swift.swiftconstvalues"), or, when the whole module is compiled at
    # once (release builds), a single "<Module>-primary.swiftconstvalues". The newest one of the app
    # target (AppDelegate.swift's, or the module's) marks its directory of the latest build. Only
    # this configuration's directories count, so a release build never takes a debug build's values.
    local wmo_name="$PRODUCT-primary.swiftconstvalues"
    while IFS= read -r -d '' file; do
        if [[ -z "$marker" || "$file" -nt "$marker" ]]; then
            marker="$file"
        fi
    done < <(find "$scratch" -ipath "$scratch/*/$CONFIGURATION/*" \( -name 'AppDelegate.swiftconstvalues' \
        -o -name 'AppDelegate.swift.swiftconstvalues' -o -name "$wmo_name" \) -print0)
    if [[ -z "$marker" ]]; then
        echo "error: the compiler wrote no $CONFIGURATION .swiftconstvalues files for $PRODUCT under $scratch" \
            "(looked for AppDelegate.swiftconstvalues, AppDelegate.swift.swiftconstvalues, $wmo_name)" >&2
        exit 1
    fi
    local directory
    directory="$(dirname "$marker")"
    : > "$sources"
    : > "$const_values"
    local whole_module=0
    if [[ "$(basename "$marker")" == "$wmo_name" ]]; then
        whole_module=1
        printf '%s\n' "$marker" >> "$const_values"
    fi
    # Only files of current sources, so leftovers of deleted files don't count.
    while IFS= read -r -d '' file; do
        printf '%s\n' "$file" >> "$sources"
        if [[ "$whole_module" == 1 ]]; then
            continue
        fi
        local name
        name="$(basename "$file" .swift)"
        for candidate in "$directory/$name.swiftconstvalues" "$directory/$name.swift.swiftconstvalues"; do
            if [[ -f "$candidate" ]]; then
                printf '%s\n' "$candidate" >> "$const_values"
            fi
        done
    done < <(find "$ROOT/Sources/$PRODUCT" -name '*.swift' -print0)

    local arch
    case "$directory" in
        *arm64*) arch=arm64 ;;
        *x86_64*) arch=x86_64 ;;
        *) arch="$(uname -m)" ;;
    esac
    "$APPINTENTS_PROCESSOR" \
        --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
        --module-name "$PRODUCT" \
        --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" \
        --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" \
        --platform-family macOS \
        --deployment-target "$MINIMUM_MACOS" \
        --target-triple "$arch-apple-macos$MINIMUM_MACOS" \
        --source-file-list "$sources" \
        --swift-const-vals-list "$const_values" \
        --output "$APP/Contents/Resources" \
        --force
    if [[ ! -s "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata" ]]; then
        echo "error: App Intents metadata extraction produced no nonempty Metadata.appintents/extract.actionsdata" >&2
        exit 1
    fi
    echo "App Intents metadata: $APP/Contents/Resources/Metadata.appintents"
}
if [[ "$APPINTENTS_ENABLED" == 1 ]]; then
    extract_app_intents_metadata
elif [[ -z "$APPINTENTS_PROCESSOR" ]]; then
    echo "note: appintentsmetadataprocessor needs Xcode; Siri and Shortcuts won't list this build's actions." >&2
fi

ENTITLEMENTS="$ROOT/Resources/CybokronDockGroups.entitlements"
# Signing goes inside-out and never uses `codesign --deep`: --deep would re-sign every nested
# executable with the app's entitlements (giving the CLI the location entitlement, and dropping a
# future widget extension's sandbox). Each nested executable is signed first with its own
# entitlements, then the outer bundle with the app's.
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    # Release builds: Developer ID signature with the hardened runtime and a secure timestamp, as
    # notarization requires.
    SIGN_ARGS=(--force --sign "$CODESIGN_IDENTITY" --options runtime --timestamp)
else
    SIGN_ARGS=(--force --sign - --options runtime --timestamp=none)
fi
# Only the CLI may be nested code today; anything else (e.g. a Contents/PlugIns/*.appex) needs a
# signing step with its own entitlements here, before the app is signed.
while IFS= read -r -d '' nested; do
    if [[ "$nested" != "$CLI" && "$nested" != "$APP/Contents/MacOS/$APP_NAME" ]]; then
        echo "error: unexpected nested code $nested; add an inside-out signing step for it" >&2
        exit 1
    fi
done < <(find "$APP/Contents/MacOS" "$APP/Contents/PlugIns" "$APP/Contents/Frameworks" \
    "$APP/Contents/Library" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
# 1. The CLI: no entitlements.
codesign "${SIGN_ARGS[@]}" "$CLI"
# 2. The app bundle, last, with the app's entitlements and without --deep.
codesign "${SIGN_ARGS[@]}" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --strict "$CLI"
codesign --verify --deep --strict "$APP"
# The CLI must carry no entitlements of its own (in particular not the app's location one).
if codesign -d --entitlements - "$CLI" 2>/dev/null | grep -q '<key>\|\[Key\]'; then
    echo "error: $CLI carries entitlements:" >&2
    codesign -d --entitlements - "$CLI" >&2
    exit 1
fi

echo "Built $APP"
lipo -archs "$APP/Contents/MacOS/$APP_NAME"
