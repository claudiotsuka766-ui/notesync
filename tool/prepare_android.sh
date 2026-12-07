#!/usr/bin/env bash
# Gera a pasta android/ (se ainda não existir) e aplica os ajustes do NoteSync.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter create --platforms=android --org com.otsuka --project-name notesync . >/dev/null

GRADLE=android/app/build.gradle.kts
[ -f "$GRADLE" ] || GRADLE=android/app/build.gradle
# Firebase Authentication exige Android 6.0 (API 23) ou superior.
sed -i -E 's/minSdk(Version)?( =|) flutter\.minSdkVersion/minSdk\1\2 23/' "$GRADLE"
grep -nE 'minSdk' "$GRADLE"

MANIFEST=android/app/src/main/AndroidManifest.xml
grep -q 'android.permission.INTERNET' "$MANIFEST" || \
  sed -i '0,/<application/s##<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$MANIFEST"
sed -i 's/android:label="notesync"/android:label="NoteSync"/' "$MANIFEST"
grep -n 'INTERNET\|android:label' "$MANIFEST"

# Desliga a verificação "lintVital" na compilação de release: ela trava com
# um defeito do analisador ao ler o plugin do Firebase (NoSuchMethodError).
ROOT=android/build.gradle.kts
[ -f "$ROOT" ] || ROOT=android/build.gradle
if ! grep -q 'lintVital' "$ROOT"; then
  cat >> "$ROOT" <<'GRADLE'

subprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }
}
GRADLE
fi
tail -4 "$ROOT"
