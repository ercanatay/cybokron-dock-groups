#!/usr/bin/env bash
# Checks the signature of a built app (CI runs it after scripts/build-app.sh):
#   * the bundle and all nested code verify (codesign --verify --deep --strict);
#   * the embedded CLI carries no entitlements (a `codesign --deep` app signature would have given it
#     the app's, e.g. com.apple.security.personal-information.location);
#   * the widget extension (Contents/PlugIns/CybokronDockGroupsWidget.appex) is there, verifies on
#     its own, has the app's architectures, and is sandboxed with the app group and nothing else
#     (a `--deep` app signature would have replaced them with the app's);
#   * the app itself still carries its entitlements, the app group among them.
#
#   scripts/check-signature.sh ["build/release/Cybokron Dock Groups.app"]
#
# Gatekeeper (spctl --assess --type execute) only accepts notarized Developer ID builds; the release
# job checks it after notarizing.
set -euo pipefail

APP="${1:-build/release/Cybokron Dock Groups.app}"
CLI="$APP/Contents/MacOS/cybokrondockgroups"
WIDGET="$APP/Contents/PlugIns/CybokronDockGroupsWidget.appex"
WIDGET_EXECUTABLE="$WIDGET/Contents/MacOS/CybokronDockGroupsWidget"
APP_GROUP="GJ3Y762WQ9.com.cybokron.dockgroups"

fail() {
    echo "::error::$*" >&2
    exit 1
}

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

# Writes the entitlements of $1's signature as an XML property list to $2 (an empty dictionary when
# it has none).
entitlements_plist() {
    codesign -d --entitlements - --xml "$1" 2>/dev/null > "$2" || true
    [[ -s "$2" ]] || printf '<plist version="1.0"><dict/></plist>' > "$2"
    plutil -convert xml1 "$2"
}

# The top-level keys of the entitlements plist $1, one per line, sorted.
entitlement_keys() {
    plutil -p "$1" | sed -nE 's/^  "([^"]+)" => .*/\1/p' | sort
}

# The value of the entitlement $2 in the entitlements plist $1 (an array one item per line).
# PlistBuddy, not `plutil -extract`: entitlement keys contain dots, which plutil reads as a path.
entitlement_value() {
    /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true
}

has_app_group() {
    entitlement_value "$1" com.apple.security.application-groups | sed 's/^[[:space:]]*//' | grep -qxF "$APP_GROUP"
}

codesign --verify --deep --strict --verbose=2 "$APP"

CLI_ENTITLEMENTS="$(codesign -d --entitlements - "$CLI" 2>/dev/null)"
echo "CLI entitlements: ${CLI_ENTITLEMENTS:-(none)}"
if grep -q '<key>\|\[Key\]' <<< "$CLI_ENTITLEMENTS"; then
    fail "$CLI carries entitlements; nested code must be signed inside-out without --deep"
fi

[[ -d "$WIDGET" ]] || fail "$WIDGET is missing; build with Xcode installed"
[[ -f "$WIDGET_EXECUTABLE" ]] || fail "$WIDGET has no executable"
codesign --verify --strict --verbose=2 "$WIDGET"
APP_ARCHS="$(lipo -archs "$APP/Contents/MacOS/Cybokron Dock Groups")"
WIDGET_ARCHS="$(lipo -archs "$WIDGET_EXECUTABLE")"
echo "Architectures: app $APP_ARCHS, widget extension $WIDGET_ARCHS"
[[ "$WIDGET_ARCHS" == "$APP_ARCHS" ]] || fail "the widget extension's architectures ($WIDGET_ARCHS) differ from the app's ($APP_ARCHS)"
WIDGET_PLIST="$WORK_DIR/widget.entitlements"
entitlements_plist "$WIDGET" "$WIDGET_PLIST"
WIDGET_KEYS="$(entitlement_keys "$WIDGET_PLIST")"
echo "Widget extension entitlements: $(tr '\n' ' ' <<< "$WIDGET_KEYS")"
EXPECTED_KEYS="$(printf '%s\n' com.apple.security.app-sandbox com.apple.security.application-groups | sort)"
[[ "$WIDGET_KEYS" == "$EXPECTED_KEYS" ]] \
    || fail "$WIDGET must carry exactly the app sandbox and the app group entitlements"
[[ "$(entitlement_value "$WIDGET_PLIST" com.apple.security.app-sandbox)" == true ]] || fail "$WIDGET isn't sandboxed"
has_app_group "$WIDGET_PLIST" || fail "$WIDGET lacks the app group $APP_GROUP"

APP_ENTITLEMENTS="$(codesign -d --entitlements - "$APP" 2>/dev/null)"
echo "App entitlements: $APP_ENTITLEMENTS"
if ! grep -q 'com.apple.security.personal-information.location' <<< "$APP_ENTITLEMENTS"; then
    fail "$APP lacks its location entitlement"
fi
APP_PLIST="$WORK_DIR/app.entitlements"
entitlements_plist "$APP" "$APP_PLIST"
has_app_group "$APP_PLIST" || fail "$APP lacks the app group $APP_GROUP"
if [[ -n "$(entitlement_value "$APP_PLIST" com.apple.security.app-sandbox)" ]]; then
    fail "$APP must not be sandboxed"
fi
echo "Signatures OK: CLI without entitlements, widget extension sandboxed with $APP_GROUP, app with its entitlements and $APP_GROUP."
