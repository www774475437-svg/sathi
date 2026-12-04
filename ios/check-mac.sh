#!/bin/bash
# سطحي — تقرير قصير: كيف رُفعت التطبيقات السابقة من هذا الماك؟ (لا يغيّر شيئاً، ولا يقرأ محتوى أي مفتاح)
R="$HOME/sathi-build/report.txt"; mkdir -p "$HOME/sathi-build"
{
echo "== macOS $(sw_vers -productVersion) / $(uname -m)"
echo "== apps"; ls -d /Applications/Transporter.app /Applications/Xcode*.app /Applications/Codemagic*.app 2>/dev/null
echo "== xcrun tools"; for t in altool iTMSTransporter codesign; do xcrun -f $t 2>/dev/null; done
echo "== tools"; for t in fastlane xcodegen flutter gh brew; do command -v $t; done
echo "== identities"; security find-identity -v 2>/dev/null | sed -E 's/^ *[0-9]+\) [0-9A-F]+ //' | head -8
echo "== keychains"; security list-keychains 2>/dev/null | tr -d ' "' | sed "s|$HOME|~|"
echo "== key/cert/profile/ipa files (names only)"
find "$HOME" -maxdepth 6 \( -path "$HOME/Library" -o -name node_modules -o -name .git -o -name Pods \) -prune -o \
  \( -name 'AuthKey_*.p8' -o -name '*.p12' -o -name '*.mobileprovision' -o -name '*.ipa' -o -name '*.xcarchive' -o -name 'ExportOptions*.plist' -o -name 'Fastfile' \) -print 2>/dev/null | sed "s|$HOME|~|" | head -25
ls "$HOME/Library/MobileDevice/Provisioning Profiles" "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" 2>/dev/null | head -5
echo "== home folders"; ls -d "$HOME"/*/ "$HOME"/Desktop/*/ "$HOME"/Documents/*/ 2>/dev/null | sed "s|$HOME|~|" | grep -viE "/(Library|Movies|Music|Pictures|Public|Applications)/$" | head -30
echo "== past commands"
grep -ahE "altool|iTMSTransporter|Transporter|xcodebuild|fastlane|codesign|\.ipa|mobileprovision|appstoreconnect" "$HOME/.zsh_history" "$HOME/.bash_history" 2>/dev/null \
  | sed -E 's/^: [0-9]+:[0-9]+;//; s/(-p|--password|--apiKey|-u|--username|PASSWORD=|password=)[ =]*[^ ]+/\1 ***/g' | cut -c1-220 | tail -15
} > "$R" 2>&1
pbcopy < "$R"
echo "✅ تم. التقرير نُسخ تلقائياً. ارجع إلى المحادثة والصقه فيها (⌘V) وأرسله."
