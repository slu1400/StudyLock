#!/bin/bash
# تثبيت موج (StudyLock) والحارس. شغّله من حساب المدير، مو حساب الطالب.
# يحتاج كلمة سر المدير. ما يحتاج اشتراك Apple Developer.
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
APP="/Applications/StudyLock.app"
PACK="$DIR/StudyLock-Answers.pack"
SUP="/Library/Application Support/StudyLockGuard"
LABEL="com.moj.studylock.guard"
PLIST="/Library/LaunchDaemons/$LABEL.plist"

say() { printf "\n\033[1m%s\033[0m\n" "$1"; }
ask() { read -r -p "$1 (y/n) " a; [ "$a" = "y" ] || [ "$a" = "Y" ]; }

say "١) التحقق من الملفات"
if [ ! -d "$APP" ] && [ -d "$DIR/StudyLock.app" ]; then
  echo "أنسخ StudyLock.app لمجلد Applications..."
  sudo cp -R "$DIR/StudyLock.app" "$APP"
fi
[ -d "$APP" ] || { echo "ما لقيت $APP. انسخ التطبيق لمجلد Applications أول."; exit 1; }
[ -x "$APP/Contents/MacOS/StudyLockGuard" ] || { echo "الحارس مو داخل التطبيق. ابن نسخة الإصدار (build-release.command)."; exit 1; }
[ -f "$PACK" ] || { echo "ملف الإجابات ناقص: $PACK"; exit 1; }

say "٢) حساب الطالب"
echo "الحسابات الموجودة:"; dscl . list /Users UniqueID | awk '$2 >= 501 {print "  " $1}'
read -r -p "اسم حساب الطالب المختصر (short name): " STUDENT
STUDENT_UID=$(id -u "$STUDENT" 2>/dev/null) || { echo "الحساب $STUDENT مو موجود. سوّه من إعدادات النظام ← المستخدمون والمجموعات كحساب عادي (Standard)."; exit 1; }
if dseditgroup -o checkmember -m "$STUDENT" admin 2>/dev/null | grep -q "^yes"; then
  echo "تحذير: حساب الطالب مدير (Admin). لازم يكون حساب عادي، وإلا يقدر يوقف الحارس."
  ask "تكمّل؟" || exit 1
fi
if [ "$(id -un)" = "$STUDENT" ]; then echo "شغّل السكربت من حساب المدير، مو حساب الطالب."; exit 1; fi

sudo -v
say "٣) تثبيت الحارس"
sudo xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
# التطبيق ملك root: الطالب ما يقدر يعدله ولا يحذفه.
sudo chown -R root:wheel "$APP"
sudo chmod -R go-w "$APP"
sudo mkdir -p "$SUP"
sudo cp "$APP/Contents/MacOS/StudyLockGuard" "$SUP/StudyLockGuard"
sudo cp "$PACK" "$SUP/StudyLock-Answers.pack"
printf '{"studentUser":"%s","studentUID":%s,"appPath":"%s"}\n' "$STUDENT" "$STUDENT_UID" "$APP" | sudo tee "$SUP/config.json" >/dev/null
sudo chown -R root:wheel "$SUP"
sudo chmod 700 "$SUP" "$SUP/StudyLockGuard"
sudo chmod 600 "$SUP/StudyLock-Answers.pack" "$SUP/config.json"

sudo tee "$PLIST" >/dev/null <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$SUP/StudyLockGuard</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>5</integer>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PL
sudo chown root:wheel "$PLIST"
sudo chmod 644 "$PLIST"
sudo launchctl bootout system "$PLIST" 2>/dev/null || true
sudo launchctl bootstrap system "$PLIST"
sudo launchctl enable "system/$LABEL"
sleep 2
if sudo launchctl print "system/$LABEL" >/dev/null 2>&1; then echo "الحارس شغال."; else echo "الحارس ما اشتغل. شوف $SUP/guard.log"; fi

say "٤) تقوية الجهاز (كل خطوة تسألك)"
if ask "أقفل حساب الضيف (Guest)؟"; then sudo sysadminctl -guestAccount off || true; fi
if ask "أقفل تبديل المستخدمين السريع؟"; then sudo defaults write /Library/Preferences/.GlobalPreferences MultipleSessionEnabled -bool false; fi
if ask "أطفي التحديث التلقائي لـmacOS طول الفترة؟"; then
  sudo softwareupdate --schedule off >/dev/null 2>&1 || true
  sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates -bool false
  sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload -bool false
  sudo defaults write /Library/Preferences/com.apple.commerce AutoUpdate -bool false
fi
if fdesetup status | grep -q "On"; then
  echo "FileVault شغال: الماك يلغي الدخول التلقائي معه. طفّه من إعدادات النظام ← الخصوصية والأمان ← FileVault (ياخذ وقت)."
fi
if ask "أفعّل الدخول التلقائي لحساب $STUDENT؟ (بيطلب كلمة سر الطالب)"; then
  sudo sysadminctl -autologin set -userName "$STUDENT" -password - || echo "ما قدرت. فعّله من إعدادات النظام ← المستخدمون والمجموعات ← الدخول التلقائي."
fi

say "باقي خطوات يدوية (مرة وحدة):"
cat <<TXT
- احتفظ بكلمة سر حساب الطالب عندك (الشخص الثاني). الوضع الآمن يطلبها.
- من حساب الطالب: إعدادات النظام ← شاشة القفل ← «اطلب كلمة السر بعد بداية شاشة التوقف أو السكون»: أبداً.
- من حساب الطالب: فعّل وضع تركيز (Focus) طول الفترة، وأطفي Hot Corners.
- ماك Intel: حط كلمة سر firmware من الريكفري.
- احذف هذا المجلد (فيه ملف الإجابات) أو خله في حساب المدير.
- ادخل حساب الطالب: موج يفتح لحاله. الطالب يسوي أول ٣ خطوات، وأنت الرقم السري وكود الطوارئ.
TXT
echo
echo "خلصنا."
