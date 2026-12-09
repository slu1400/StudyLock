#!/bin/bash
# تثبيت موج (StudyLock) والحارس. يشتغل على نفس حسابك أو على حساب ثاني.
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

say "٢) الحساب اللي يتقفل"
ME="$(id -un)"
echo "الافتراضي: نفس حسابك ($ME). لو تبي حساب ثاني اكتب اسمه المختصر."
read -r -p "اسم الحساب [$ME]: " STUDENT
STUDENT="${STUDENT:-$ME}"
id -u "$STUDENT" >/dev/null 2>&1 || { echo "الحساب $STUDENT مو موجود."; exit 1; }

sudo -v
say "٣) تثبيت الحارس"
sudo /bin/bash "$APP/Contents/Resources/Installer/install-guard.sh" "$STUDENT" "$APP" "$PACK"
echo "الحارس شغال."

say "٣ب) التحديث التلقائي"
if sudo test -f "$SUP/update.json"; then
  echo "رمز GitHub محفوظ من قبل. التطبيق يتحدث تلقائياً."
else
  echo "عشان موج يحدّث نفسه، يحتاج رمز GitHub (Fine-grained) على مستودع StudyLock بصلاحية Contents: Read بس."
  echo "تسويه من: github.com/settings/personal-access-tokens/new  (تقدر تتخطى وتضيفه بعدين من لوحة الشخص الثاني ← التحديثات)"
  read -r -s -p "الرمز (Enter للتخطي): " GH_TOKEN; echo
  if [ -n "$GH_TOKEN" ]; then
    umask 077
    TMP=$(mktemp)
    printf '{"token":"%s"}\n' "$GH_TOKEN" > "$TMP"
    sudo install -o root -g wheel -m 600 "$TMP" "$SUP/update.json"
    rm -f "$TMP"
    unset GH_TOKEN
    echo "انحفظ. الحارس يتحقق من التحديثات كل ٦ ساعات."
  fi
fi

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
- إعدادات النظام ← شاشة القفل ← «اطلب كلمة السر بعد بداية شاشة التوقف أو السكون»: أبداً.
- فعّل وضع تركيز (Focus) طول الفترة، وأطفي Hot Corners.
- افتح موج وابدأ الإعداد. الرقم السري وكود الطوارئ خلهم عند شخص تثق فيه.
TXT
echo
echo "خلصنا."
