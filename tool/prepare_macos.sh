#!/usr/bin/env bash
# macOS desktop build preparation for the SecureVision Admin app.
# The repo holds only lib/, pubspec.yaml and tool/; the macos/ project is generated here at build time.
set -euo pipefail
cd "$(dirname "$0")/.."

# Bundle id = ORG + camel-cased project name -> com.securevision.securevisionAdmin
ORG="${ADMIN_ORG:-com.securevision}"

# 1) macOS project
if [ ! -d macos ]; then
  flutter create --no-pub --org "$ORG" --project-name securevision_admin --platforms macos .
fi
rm -f test/widget_test.dart

# 2) Sandbox entitlements (outgoing network for the Firebase REST calls), display name, window size.
#    The app talks to Firebase over plain HTTPS, so it needs no keychain access and stays sandboxed.
python3 - <<'PY'
import plistlib, os
for f in ['macos/Runner/DebugProfile.entitlements', 'macos/Runner/Release.entitlements']:
    d = plistlib.load(open(f, 'rb'))
    d['com.apple.security.network.client'] = True
    plistlib.dump(d, open(f, 'wb'))

p = 'macos/Runner/Info.plist'
d = plistlib.load(open(p, 'rb'))
d['CFBundleDisplayName'] = 'SecureVision Admin'
plistlib.dump(d, open(p, 'wb'))

# A window big enough for the sidebar layout (non-fatal if the template differs).
w = 'macos/Runner/MainFlutterWindow.swift'
if os.path.exists(w):
    s = open(w).read()
    old = 'self.setFrame(windowFrame, display: true)'
    if old in s and 'minSize' not in s:
        s = s.replace(old,
            'self.setFrame(NSRect(x: windowFrame.origin.x, y: windowFrame.origin.y, width: 1180, height: 760), display: true)\n'
            '    self.minSize = NSSize(width: 960, height: 640)')
        open(w, 'w').write(s)
print('macOS project prepared')
PY
echo "macOS preparation done."
