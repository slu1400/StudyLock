#!/bin/bash
# تثبيت الحارس بدون أسئلة. يشتغل بصلاحيات root (من زر التثبيت داخل التطبيق أو من install.command).
# الاستخدام: install-guard.sh <اسم الحساب> <مسار التطبيق المصدر> <ملف الإجابات>
set -euo pipefail
USER_NAME="$1"; SRC_APP="$2"; PACK="$3"
APP="/Applications/StudyLock.app"
SUP="/Library/Application Support/StudyLockGuard"
LABEL="com.moj.studylock.guard"
PLIST="/Library/LaunchDaemons/$LABEL.plist"

[ "$(id -u)" = "0" ] || { echo "يحتاج صلاحيات المدير"; exit 1; }
USER_UID=$(id -u "$USER_NAME") || { echo "الحساب $USER_NAME مو موجود"; exit 1; }
[ -f "$PACK" ] || { echo "ملف الإجابات ناقص: $PACK"; exit 1; }

SRC_REAL=$(cd "$SRC_APP" && pwd -P)
if [ "$SRC_REAL" != "$APP" ]; then
  rm -rf "$APP"
  ditto "$SRC_APP" "$APP"
fi
[ -x "$APP/Contents/MacOS/StudyLockGuard" ] || { echo "الحارس مو داخل التطبيق"; exit 1; }

xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
chown -R root:wheel "$APP"
chmod -R go-w "$APP"

launchctl bootout "system/$LABEL" 2>/dev/null || true
mkdir -p "$SUP"
cp "$APP/Contents/MacOS/StudyLockGuard" "$SUP/StudyLockGuard"
cp "$PACK" "$SUP/StudyLock-Answers.pack"
printf '{"studentUser":"%s","studentUID":%s,"appPath":"%s"}\n' "$USER_NAME" "$USER_UID" "$APP" > "$SUP/config.json"
chown -R root:wheel "$SUP"
chmod 700 "$SUP" "$SUP/StudyLockGuard"
chmod 600 "$SUP/StudyLock-Answers.pack" "$SUP/config.json"

cat > "$PLIST" <<PL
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
chown root:wheel "$PLIST"
chmod 644 "$PLIST"
launchctl bootstrap system "$PLIST"
launchctl enable "system/$LABEL"

for i in 1 2 3 4 5 6 7 8 9 10; do
  [ -S /var/run/studylock/guard.sock ] && { echo "OK"; exit 0; }
  sleep 1
done
echo "الحارس ما اشتغل. شوف $SUP/guard.log"
exit 1
