#!/usr/bin/env bash
# Checks the signature of a built app (CI runs it after scripts/build-app.sh):
#   * the bundle and all nested code verify (codesign --verify --deep --strict);
#   * the embedded CLI carries no entitlements (a `codesign --deep` app signature would have given it
#     the app's, e.g. com.apple.security.personal-information.location);
#   * the app itself still carries its entitlements.
#
#   scripts/check-signature.sh ["build/release/Cybokron Dock Groups.app"]
#
# Gatekeeper (spctl --assess --type execute) only accepts notarized Developer ID builds; the release
# job checks it after notarizing.
set -euo pipefail

APP="${1:-build/release/Cybokron Dock Groups.app}"
CLI="$APP/Contents/MacOS/cybokrondockgroups"

codesign --verify --deep --strict --verbose=2 "$APP"

CLI_ENTITLEMENTS="$(codesign -d --entitlements - "$CLI" 2>/dev/null)"
echo "CLI entitlements: ${CLI_ENTITLEMENTS:-(none)}"
if grep -q '<key>\|\[Key\]' <<< "$CLI_ENTITLEMENTS"; then
    echo "::error::$CLI carries entitlements; nested code must be signed inside-out without --deep" >&2
    exit 1
fi

APP_ENTITLEMENTS="$(codesign -d --entitlements - "$APP" 2>/dev/null)"
echo "App entitlements: $APP_ENTITLEMENTS"
if ! grep -q 'com.apple.security.personal-information.location' <<< "$APP_ENTITLEMENTS"; then
    echo "::error::$APP lacks its location entitlement" >&2
    exit 1
fi
