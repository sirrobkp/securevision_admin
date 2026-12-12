#!/usr/bin/env bash
# Run after the Podfile exists (flutter build macos --config-only).
#  - Pod resource bundles must not ask for a Development Team (same as your Kibo Trade script).
#  - Firebase needs macOS 10.15+, so raise the Podfile platform and any lower pod target.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -f macos/Podfile ]; then echo "WARNING: macos/Podfile not found - skipping"; exit 0; fi
python3 - <<'PY'
import re
p = 'macos/Podfile'
s = open(p).read()

# 1) deployment target
def ver(v): return tuple(int(x) for x in v.split('.'))
def bump(m):
    return m.group(0) if ver(m.group(1)) >= (10, 15) else "platform :osx, '10.15'"
s = re.sub(r"platform :osx, '([0-9.]+)'", bump, s)

# 2) signing off for pod resource bundles + minimum target for every pod
if 'CODE_SIGNING_ALLOWED' in s:
    print('Podfile signing already patched')
else:
    inject = """    if target.respond_to?(:product_type) && target.product_type == 'com.apple.product-type.bundle'
      target.build_configurations.each do |config|
        config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
      end
    end
    target.build_configurations.each do |config|
      v = config.build_settings['MACOSX_DEPLOYMENT_TARGET']
      if v.nil? || Gem::Version.new(v.to_s) < Gem::Version.new('10.15')
        config.build_settings['MACOSX_DEPLOYMENT_TARGET'] = '10.15'
      end
    end
"""
    new = re.sub(r"(flutter_additional_macos_build_settings\(target\)\n)", lambda m: m.group(1) + inject, s, count=1)
    if new == s:
        raise SystemExit('Could not find flutter_additional_macos_build_settings(target) in Podfile')
    s = new
    print('Podfile patched')
open(p, 'w').write(s)
PY
