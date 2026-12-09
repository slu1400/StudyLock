#!/bin/bash
# إزالة موج والحارس. من حساب المدير. (الأفضل بعد ما تنتهي الفترة أو بعد «إيقاف مؤقت».)
set -uo pipefail
LABEL="com.moj.studylock.guard"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
SUP="/Library/Application Support/StudyLockGuard"
sudo -v
sudo launchctl bootout "system/$LABEL" 2>/dev/null || sudo launchctl bootout system "$PLIST" 2>/dev/null || true
sudo rm -f "$PLIST"
read -r -p "تحتفظ بنسخة من الإحصائيات والسجل؟ (y/n) " keep
if [ "$keep" = "y" ]; then
  DEST="$HOME/Desktop/StudyLock-backup-$(date +%Y%m%d-%H%M)"
  sudo cp -R "$SUP" "$DEST" && sudo chown -R "$(id -un)" "$DEST" && echo "النسخة في $DEST"
fi
sudo rm -rf "$SUP" /var/run/studylock
pkill -x StudyLock 2>/dev/null || sudo pkill -x StudyLock 2>/dev/null || true
read -r -p "أحذف التطبيق من Applications؟ (y/n) " del
[ "$del" = "y" ] && sudo rm -rf /Applications/StudyLock.app
cat <<TXT

انشال الحارس. يدوياً من حساب المدير لو تبي:
- ترجّع FileVault والتحديث التلقائي:  sudo softwareupdate --schedule on
- ترجّع تبديل المستخدمين:  sudo defaults write /Library/Preferences/.GlobalPreferences MultipleSessionEnabled -bool true
- تطفي الدخول التلقائي:  sudo sysadminctl -autologin off
- تعطي الطالب كلمة سر حسابه أو تغيرها.
TXT
