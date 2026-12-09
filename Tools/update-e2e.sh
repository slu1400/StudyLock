#!/bin/bash
# تجربة التحديث التلقائي كاملة على ماك CI: يثبّت البناء 1، وينشر البناء 2 في إصدار تجريبي،
# ويتأكد إن الحارس نزّله وركّبه واشتغل بعده.
set -euo pipefail
cd "$(dirname "$0")/.."
TAG="update-e2e"
REPO="${GITHUB_REPOSITORY:?}"
BUILD_NUMBER=1 ./build-release.command >/dev/null
rm -rf /tmp/v1 && cp -R Dist /tmp/v1
BUILD_NUMBER=2 ./build-release.command >/dev/null
gh release delete "$TAG" --yes --cleanup-tag 2>/dev/null || true
gh release create "$TAG" Dist/StudyLock-update.zip --prerelease --title "update e2e" --notes "تجربة CI للتحديث التلقائي" --target "$GITHUB_SHA"
gh release upload "$TAG" Dist/StudyLock-version.json

SUP="/Library/Application Support/StudyLockGuard"
sudo /bin/bash StudyLock/Resources/Installer/install-guard.sh "$(id -un)" /tmp/v1/StudyLock/StudyLock.app /tmp/v1/StudyLock/StudyLock-Answers.pack
echo "المثبت: $(defaults read /Applications/StudyLock.app/Contents/Info.plist CFBundleVersion)"
printf '{"token":"%s","tag":"%s"}\n' "$GH_TOKEN" "$TAG" | sudo tee "$SUP/update.json" >/dev/null
sudo chmod 600 "$SUP/update.json"

python3 - <<'PY'
import socket, json
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect("/var/run/studylock/guard.sock")
s.sendall(json.dumps({"checkForUpdates": {}}).encode()); s.shutdown(socket.SHUT_WR)
data = b""
while True:
    c = s.recv(65536)
    if not c: break
    data += c
print("رد الحارس:", json.loads(data).get("payload"))
PY

ok=0
for i in $(seq 1 90); do
  sleep 2
  if sudo grep -q "اشتغل البناء 2" "$SUP/guard.log" 2>/dev/null && [ -S /var/run/studylock/guard.sock ]; then ok=1; break; fi
done
echo "----- guard.log"
sudo cat "$SUP/guard.log"
echo "-----"
B=$(defaults read /Applications/StudyLock.app/Contents/Info.plist CFBundleVersion)
echo "بعد التحديث: $B"
gh release delete "$TAG" --yes --cleanup-tag || true
[ "$ok" = 1 ] && [ "$B" = 2 ] || { echo "التحديث فشل"; exit 1; }
sudo test ! -e "$SUP/updates/backup" || { echo "النسخة الاحتياطية ما انمسحت"; exit 1; }
echo "التحديث التلقائي اشتغل: 1 ← 2"
