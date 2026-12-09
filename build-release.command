#!/bin/bash
# يبني نسخة الإصدار (بدون المخرج السري والساعة المزيفة) ويجهز مجلد Dist وملف DMG.
# يحتاج Xcode كامل. ما يحتاج اشتراك Apple Developer: التوقيع محلي (Sign to Run Locally).
set -euo pipefail
cd "$(dirname "$0")"
echo "١) المحتوى وفصل الإجابات"
python3 Tools/ContentBuilder.py
echo "٢) البناء (Release)"
mkdir -p Build
if ! xcodebuild -project StudyLock.xcodeproj -scheme StudyLock -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath Build/DerivedData CODE_SIGN_IDENTITY=- build > Build/xcodebuild.log 2>&1; then
  grep -E "error:" Build/xcodebuild.log | sort -u | head -100
  echo "البناء فشل. السجل كامل في Build/xcodebuild.log"
  exit 1
fi
tail -n 2 Build/xcodebuild.log
APP="Build/DerivedData/Build/Products/Release/StudyLock.app"
echo "٣) فحص نسخة الإصدار"
if LC_ALL=C grep -a -q -e "devAddStudySeconds" -e "أدوات التطوير" "$APP/Contents/MacOS/StudyLock"; then
  echo "خطأ: كود المخرج السري موجود في نسخة الإصدار"; exit 1
fi
if find "$APP" -name "*.pack" | grep -q .; then echo "خطأ: ملف الإجابات داخل التطبيق"; exit 1; fi
[ -x "$APP/Contents/MacOS/StudyLockGuard" ] || { echo "خطأ: الحارس مو داخل التطبيق"; exit 1; }
echo "النسخة نظيفة: بدون مخرج، والإجابات برا التطبيق، والحارس داخله."
echo "٤) Dist وDMG"
rm -rf Dist && mkdir -p Dist/StudyLock
cp -R "$APP" Dist/StudyLock/
cp Build/StudyLock-Answers.pack install.command uninstall.command Dist/StudyLock/
cp "دليل الشخص الثاني.md" "طريقة التثبيت.md" Dist/StudyLock/ 2>/dev/null || true
chmod +x Dist/StudyLock/*.command
ln -s /Applications Dist/StudyLock/Applications
hdiutil create -volname StudyLock -srcfolder Dist/StudyLock -ov -format UDZO Dist/StudyLock.dmg >/dev/null
echo "جاهز: Dist/StudyLock.dmg"
echo "التثبيت: افتح الـDMG من حساب المدير، وشغّل install.command."
