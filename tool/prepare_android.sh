#!/usr/bin/env bash
# Gera a pasta android/ (se ainda não existir) e aplica os ajustes do NoteSync.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter create --platforms=android --org com.otsuka --project-name notesync . >/dev/null

GRADLE=android/app/build.gradle.kts
[ -f "$GRADLE" ] || GRADLE=android/app/build.gradle
# Android 7.0 (API 24) ou superior: exigência do plugin de notificações
# (o Firebase Authentication pede 23).
sed -i -E 's/minSdk(Version)?( =|) (flutter\.minSdkVersion|23)$/minSdk\1\2 24/' "$GRADLE"
grep -nE 'minSdk' "$GRADLE"

# Notificações agendadas (flutter_local_notifications): compilar com o
# Android 37 e ativar o "desugaring" das bibliotecas Java.
python3 - "$GRADLE" <<'PY2'
import sys
path = sys.argv[1]
src = open(path).read()
kts = path.endswith('.kts')
if kts:
    src = src.replace('compileSdk = flutter.compileSdkVersion', 'compileSdk = 37')
    if 'isCoreLibraryDesugaringEnabled' not in src:
        src = src.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
    if 'desugar_jdk_libs' not in src:
        src += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
else:
    src = src.replace('compileSdk = flutter.compileSdkVersion', 'compileSdk = 37')
    src = src.replace('compileSdkVersion flutter.compileSdkVersion', 'compileSdkVersion 37')
    if 'coreLibraryDesugaringEnabled' not in src:
        src = src.replace('compileOptions {', 'compileOptions {\n        coreLibraryDesugaringEnabled true', 1)
    if 'desugar_jdk_libs' not in src:
        src += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
for need in ('37', 'desugar_jdk_libs'):
    if need not in src:
        sys.exit('prepare_android: não consegui ajustar ' + path + ' (' + need + ')')
open(path, 'w').write(src)
PY2
grep -nE 'compileSdk|Desugaring|desugar' "$GRADLE"

MANIFEST=android/app/src/main/AndroidManifest.xml
grep -q 'android.permission.INTERNET' "$MANIFEST" || \
  sed -i '0,/<application/s##<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$MANIFEST"
sed -i 's/android:label="notesync"/android:label="NoteSync"/' "$MANIFEST"
# Lembretes agendados: religar após reiniciar o aparelho e exibir no horário.
grep -q 'RECEIVE_BOOT_COMPLETED' "$MANIFEST" || \
  sed -i '0,/<application/s##<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <application#' "$MANIFEST"
if ! grep -q 'ScheduledNotificationReceiver' "$MANIFEST"; then
  python3 - "$MANIFEST" <<'PY2'
import sys
path = sys.argv[1]
src = open(path).read()
rec = '''        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
'''
if '</application>' not in src:
    sys.exit('prepare_android: </application> não encontrado')
open(path, 'w').write(src.replace('</application>', rec + '    </application>', 1))
PY2
fi
grep -n 'INTERNET\|BOOT_COMPLETED\|ScheduledNotification\|android:label' "$MANIFEST"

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

# Alguns plugins (file_picker, open_filex) ainda declaram compileSdk 34, mas
# as bibliotecas atuais do Android (androidx.core 1.19) exigem 37. Eleva o
# compileSdk dos plugins antes que o Gradle os avalie (o bloco precisa vir
# antes de "evaluationDependsOn(":app")").
if ! grep -q 'NOTESYNC_COMPILE_SDK' "$ROOT"; then
  python3 - "$ROOT" <<'PY'
import sys
path = sys.argv[1]
src = open(path).read()
block = '''// NOTESYNC_COMPILE_SDK
subprojects {
    afterEvaluate {
        if (plugins.hasPlugin("com.android.library")) {
            val android = extensions.getByName("android")
            val atual = android.withGroovyBuilder { getProperty("compileSdkVersion") }?.toString()
            // "android-34", "android-37.0"...: só os dígitos iniciais contam.
            val nivel = atual?.substringAfter("android-")?.takeWhile { it.isDigit() }?.toIntOrNull() ?: 0
            if (nivel in 1..36) android.withGroovyBuilder { "compileSdkVersion"(37) }
        }
    }
}
'''
anchor = 'subprojects {\n    project.evaluationDependsOn(":app")'
if anchor not in src:
    sys.exit("prepare_android: não achei evaluationDependsOn em " + path)
open(path, 'w').write(src.replace(anchor, block + anchor, 1))
PY
fi
grep -n 'NOTESYNC_COMPILE_SDK\|evaluationDependsOn' "$ROOT"
