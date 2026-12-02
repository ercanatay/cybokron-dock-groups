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
#
# With Xcode installed it also builds the widget extension (SwiftPM can't build app extensions):
# `xcodebuild -target CybokronDockGroupsWidget` from the XcodeGen project, unsigned, copied to
# Contents/PlugIns/CybokronDockGroupsWidget.appex, with the App Intents metadata Xcode extracts for
# its Control Center control (required). Command Line Tools builds leave it out (the app
# works without widgets); a release build signed with CODESIGN_IDENTITY fails without it.
#
# Signing is inside-out, never `codesign --deep`: the CLI (no entitlements), then the widget
# extension (its own sandbox + app group entitlements), then the app (its entitlements).
set -euo pipefail

CONFIGURATION="${1:-debug}"
case "$CONFIGURATION" in
    debug | release) ;;
    *) echo "usage: $0 [debug|release]" >&2; exit 64 ;;
esac

APP_NAME="Cybokron Dock Groups"
BUNDLE_ID="com.cybokron.dockgroups"
MARKETING_VERSION="0.24.0"
# CFBundleVersion: major * 10000 + minor * 100 + patch of MARKETING_VERSION (0.24.0 → 2400; scripts/check-version.sh).
BUILD_NUMBER="2400"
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

WIDGET_NAME="CybokronDockGroupsWidget"
WIDGET="$APP/Contents/PlugIns/$WIDGET_NAME.appex"
WIDGET_ENTITLEMENTS="$ROOT/Resources/$WIDGET_NAME.entitlements"
xcode_available() {
    local developer
    developer="$(xcode-select -p 2>/dev/null || true)"
    [[ -n "$developer" && "$developer" != *CommandLineTools* ]] && xcodebuild -version >/dev/null 2>&1
}
build_widget_extension() {
    local xcode_configuration archs products log built
    case "$CONFIGURATION" in
        debug) xcode_configuration=Debug ;;
        release) xcode_configuration=Release ;;
    esac
    if [[ "${UNIVERSAL:-0}" == 1 ]]; then
        archs="arm64 x86_64"
    else
        archs="$(uname -m)"
    fi
    products="$WORK_DIR/xcbuild"
    log="$WORK_DIR/xcodebuild-widget.log"
    # Unsigned: it is signed below with its own entitlements, before the app.
    if ! xcodebuild -project "$ROOT/CybokronDockGroups.xcodeproj" -target "$WIDGET_NAME" \
        -configuration "$xcode_configuration" ARCHS="$archs" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
        SYMROOT="$products" OBJROOT="$products/obj" build > "$log" 2>&1; then
        tail -n 60 "$log" >&2
        echo "error: xcodebuild couldn't build the widget extension ($WIDGET_NAME)" >&2
        exit 1
    fi
    built="$products/$xcode_configuration/$WIDGET_NAME.appex"
    if [[ ! -f "$built/Contents/MacOS/$WIDGET_NAME" ]]; then
        echo "error: xcodebuild produced no $WIDGET_NAME.appex with an executable" >&2
        exit 1
    fi
    # Xcode extracts the extension's App Intents metadata (the Control Center control's intents)
    # into the .appex; without it macOS can't configure or run the control.
    if [[ ! -s "$built/Contents/Resources/Metadata.appintents/extract.actionsdata" ]]; then
        echo "error: the widget extension has no App Intents metadata (Metadata.appintents/extract.actionsdata)" >&2
        exit 1
    fi
    mkdir -p "$APP/Contents/PlugIns"
    ditto "$built" "$WIDGET"
    # The `Widget` string table resolves in the extension's own bundle: make sure every language's
    # Widget.strings is in the .appex (Xcode's resources phase copies them; this adds what's missing).
    for lproj in "$ROOT"/Resources/*.lproj; do
        [[ -f "$lproj/Widget.strings" ]] || continue
        mkdir -p "$WIDGET/Contents/Resources/$(basename "$lproj")"
        cp "$lproj/Widget.strings" "$WIDGET/Contents/Resources/$(basename "$lproj")/Widget.strings"
        plutil -lint "$WIDGET/Contents/Resources/$(basename "$lproj")/Widget.strings" >/dev/null
    done
    echo "Widget extension: $WIDGET"
    echo "Widget App Intents metadata: $WIDGET/Contents/Resources/Metadata.appintents"
}
if xcode_available; then
    build_widget_extension
elif [[ "$CONFIGURATION" == release && -n "${CODESIGN_IDENTITY:-}" ]]; then
    echo "error: a signed release build needs Xcode for the widget extension ($WIDGET_NAME)" >&2
    exit 1
else
    echo "note: the widget extension needs Xcode; this build has no widgets." >&2
fi

ENTITLEMENTS="$ROOT/Resources/CybokronDockGroups.entitlements"
# Signing goes inside-out and never uses `codesign --deep`: --deep would re-sign every nested
# executable with the app's entitlements (giving the CLI the location entitlement, and dropping the
# widget extension's sandbox). Each nested executable is signed first with its own entitlements,
# then the outer bundle with the app's.
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    # Release builds: Developer ID signature with the hardened runtime and a secure timestamp, as
    # notarization requires.
    SIGN_ARGS=(--force --sign "$CODESIGN_IDENTITY" --options runtime --timestamp)
else
    SIGN_ARGS=(--force --sign - --options runtime --timestamp=none)
fi
# Only the CLI and the widget extension may be nested code; anything else needs a signing step
# with its own entitlements here, before the app is signed. The extension itself holds nothing but
# its executable (it links its code statically), so signing it signs all of it.
while IFS= read -r -d '' nested; do
    if [[ "$nested" != "$CLI" && "$nested" != "$APP/Contents/MacOS/$APP_NAME" && "$nested" != "$WIDGET" ]]; then
        echo "error: unexpected nested code $nested; add an inside-out signing step for it" >&2
        exit 1
    fi
done < <(find "$APP/Contents/MacOS" "$APP/Contents/PlugIns" "$APP/Contents/Frameworks" \
    "$APP/Contents/Library" "$APP/Contents/XPCServices" "$APP/Contents/Helpers" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
if [[ -d "$WIDGET" ]]; then
    while IFS= read -r -d '' nested; do
        if [[ "$nested" != "$WIDGET/Contents/MacOS/$WIDGET_NAME" ]]; then
            echo "error: unexpected nested code $nested in the widget extension; add an inside-out signing step for it" >&2
            exit 1
        fi
    done < <(find "$WIDGET/Contents/MacOS" "$WIDGET/Contents/PlugIns" "$WIDGET/Contents/Frameworks" \
        "$WIDGET/Contents/Library" "$WIDGET/Contents/XPCServices" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
fi
# 1. The CLI: no entitlements.
codesign "${SIGN_ARGS[@]}" "$CLI"
# 2. The widget extension: sandboxed, with the app group and nothing else.
if [[ -d "$WIDGET" ]]; then
    codesign "${SIGN_ARGS[@]}" --entitlements "$WIDGET_ENTITLEMENTS" "$WIDGET"
fi
# 3. The app bundle, last, with the app's entitlements and without --deep.
codesign "${SIGN_ARGS[@]}" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --strict "$CLI"
if [[ -d "$WIDGET" ]]; then
    # Fails for an extension left unsigned.
    codesign --verify --strict "$WIDGET"
    if ! codesign -d --entitlements - "$WIDGET" 2>/dev/null | grep -q 'com.apple.security.app-sandbox'; then
        echo "error: $WIDGET isn't sandboxed:" >&2
        codesign -d --entitlements - "$WIDGET" >&2
        exit 1
    fi
    if [[ "$(lipo -archs "$WIDGET/Contents/MacOS/$WIDGET_NAME")" != "$(lipo -archs "$APP/Contents/MacOS/$APP_NAME")" ]]; then
        echo "error: the widget extension's architectures differ from the app's" >&2
        exit 1
    fi
fi
codesign --verify --deep --strict "$APP"
# The CLI must carry no entitlements of its own (in particular not the app's location one).
if codesign -d --entitlements - "$CLI" 2>/dev/null | grep -q '<key>\|\[Key\]'; then
    echo "error: $CLI carries entitlements:" >&2
    codesign -d --entitlements - "$CLI" >&2
    exit 1
fi

echo "Built $APP"
lipo -archs "$APP/Contents/MacOS/$APP_NAME"
