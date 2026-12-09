#!/bin/bash
# يبني نسخة الإصدار (بدون المخرج السري والساعة المزيفة) ويجهز مجلد Dist وملف DMG.
# يحتاج Xcode كامل. ما يحتاج اشتراك Apple Developer: التوقيع محلي (Sign to Run Locally).
set -euo pipefail
cd "$(dirname "$0")"
# رقم البناء: CI يمرر رقم التشغيل، والتحديث التلقائي يركّب أي نسخة رقمها أكبر من المثبت.
BUILD_NUMBER="${BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-0}}"
VERSION="1.$BUILD_NUMBER"
echo "النسخة $VERSION (بناء $BUILD_NUMBER)"
echo "١) المحتوى وفصل الإجابات"
python3 Tools/ContentBuilder.py
echo "٢) البناء (Release)"
mkdir -p Build
if ! xcodebuild -project StudyLock.xcodeproj -scheme StudyLock -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath Build/DerivedData CODE_SIGN_IDENTITY=- \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" MARKETING_VERSION="$VERSION" build > Build/xcodebuild.log 2>&1; then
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
echo "٥) ملفات التحديث التلقائي"
mkdir -p Dist/update
ditto "$APP" Dist/update/StudyLock.app
cp Build/StudyLock-Answers.pack Dist/update/
ditto -c -k Dist/update Dist/StudyLock-update.zip
SHA=$(shasum -a 256 Dist/StudyLock-update.zip | awk '{print $1}')
printf '{"build":%s,"version":"%s","sha256":"%s","asset":"StudyLock-update.zip"}\n' "$BUILD_NUMBER" "$VERSION" "$SHA" > Dist/StudyLock-version.json
rm -rf Dist/update
cat Dist/StudyLock-version.json
echo "جاهز: Dist/StudyLock.dmg"
echo "التثبيت: افتح الـDMG من حساب المدير، وشغّل install.command."
