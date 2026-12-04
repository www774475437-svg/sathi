#!/bin/bash
# سطحي — بناء نسخة الآيفون ورفعها إلى TestFlight من هذا الماك.
set -o pipefail
WORK="$HOME/sathi-build"
LOG="$WORK/log.txt"
mkdir -p "$WORK" && cd "$WORK" || exit 1
: > "$LOG"
step() { echo; echo "==> $1"; }
fail() { echo; echo "❌ $1"; echo "(السجل الكامل: $LOG)"; echo "صوّر هذه الشاشة وأرسلها."; exit 1; }

step "1/6 التأكد من Xcode"
if ! xcodebuild -version >/dev/null 2>&1; then
  # Xcode موجود لكنه غير مختار: نختاره لهذا التشغيل فقط
  XAPP=""
  for c in /Applications/Xcode.app /Applications/Xcode-beta.app "$HOME/Applications/Xcode.app"; do [ -d "$c" ] && XAPP="$c" && break; done
  [ -z "$XAPP" ] && XAPP="$(ls -d /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app "$HOME"/Downloads/Xcode*.app 2>/dev/null | head -1)"
  [ -z "$XAPP" ] && XAPP="$(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" 2>/dev/null | head -1)"
  [ -n "$XAPP" ] && export DEVELOPER_DIR="$XAPP/Contents/Developer"
fi
xcodebuild -version >/dev/null 2>&1 || fail "برنامج Xcode غير مثبت على هذا الماك (الموجود أدوات السطر فقط)."
xcodebuild -version | tee -a "$LOG"
echo "DEVELOPER_DIR=${DEVELOPER_DIR:-default}" >>"$LOG"

step "2/6 تجهيز xcodegen"
XG="$(command -v xcodegen || true)"
if [ -z "$XG" ]; then
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$b" ] && BREW="$b"; done
  if [ -n "$BREW" ]; then "$BREW" install xcodegen >>"$LOG" 2>&1; XG="$(dirname "$BREW")/xcodegen"; fi
fi
if [ ! -x "$XG" ]; then
  rm -rf xg xg.zip
  curl -fsSL -o xg.zip https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip && unzip -q xg.zip -d xg || fail "تعذّر تنزيل xcodegen."
  XG="$WORK/xg/xcodegen/bin/xcodegen"
fi
echo "xcodegen: $XG"

step "3/6 جلب الكود من المستودع"
rm -rf repo
git clone -q --depth 1 https://github.com/www774475437-svg/sathi repo >>"$LOG" 2>&1 || fail "تعذّر جلب الكود."
cd repo/ios || exit 1
"$XG" >>"$LOG" 2>&1 || fail "تعذّر تجهيز المشروع."

step "4/6 معرفة فريق المطوّر (Team)"
TEAM="${TEAM_ID:-}"
[ -z "$TEAM" ] && TEAM="$(security find-identity -v -p codesigning 2>/dev/null | grep -E 'Apple Distribution|iPhone Distribution' | grep -oE '\([A-Z0-9]{10}\)' | head -1 | tr -d '()')"
[ -z "$TEAM" ] && TEAM="$(defaults read com.apple.dt.Xcode IDEProvisioningTeams 2>/dev/null | grep -oE 'teamID = "?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}' | head -1)"
if [ -z "$TEAM" ]; then
  for f in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/* "$HOME/Library/MobileDevice/Provisioning Profiles"/*; do
    [ -f "$f" ] || continue
    TEAM="$(security cms -D -i "$f" 2>/dev/null | plutil -extract TeamIdentifier.0 raw - 2>/dev/null)"
    [ -n "$TEAM" ] && break
  done
fi
[ -z "$TEAM" ] && fail "لم أجد حساب المطوّر في Xcode. افتح Xcode ← Settings ← Accounts وسجّل الدخول بحساب Apple ثم أعد المحاولة."
echo "Team: $TEAM"

# مفتاح App Store Connect إن كان محفوظاً على الماك من قبل
AUTH=()
KEY="$(ls "$HOME"/.appstoreconnect/private_keys/AuthKey_*.p8 "$HOME"/private_keys/AuthKey_*.p8 "$HOME"/.private_keys/AuthKey_*.p8 2>/dev/null | head -1)"
if [ -n "$KEY" ] && [ -n "$ASC_ISSUER_ID" ]; then
  KID="$(basename "$KEY" .p8 | sed 's/AuthKey_//')"
  AUTH=(-authenticationKeyPath "$KEY" -authenticationKeyID "$KID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

BUILD="$(date +%Y%m%d%H%M)"
step "5/6 بناء التطبيق (يأخذ بضع دقائق) — رقم البناء $BUILD"
xcodebuild -project Sathi.xcodeproj -scheme Sathi -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$WORK/Sathi.xcarchive" \
  DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic CURRENT_PROJECT_VERSION="$BUILD" \
  -allowProvisioningUpdates "${AUTH[@]}" archive >>"$LOG" 2>&1 \
  || { grep -E "error:|Error|No Account|requires a provisioning" "$LOG" | tail -15; fail "فشل البناء."; }
echo "تم البناء."

step "6/6 الرفع إلى TestFlight"
METHOD="app-store-connect"
XV="$(xcodebuild -version | head -1 | grep -oE '[0-9]+' | head -1)"
[ "${XV:-16}" -lt 15 ] && METHOD="app-store"
cat > "$WORK/export.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>$METHOD</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><true/>
</dict></plist>
PL
rm -rf "$WORK/out"
xcodebuild -exportArchive -archivePath "$WORK/Sathi.xcarchive" -exportOptionsPlist "$WORK/export.plist" \
  -exportPath "$WORK/out" -allowProvisioningUpdates "${AUTH[@]}" >>"$LOG" 2>&1 \
  || { grep -iE "error|No suitable application|not found|invalid|failed" "$LOG" | tail -15; fail "فشل الرفع."; }

echo
echo "✅ تم رفع «سطحي» إلى App Store Connect (رقم البناء $BUILD)."
echo "يظهر في TestFlight بعد أن تُنهي آبل معالجته (غالباً ١٠–٣٠ دقيقة)."
