#!/usr/bin/env bash
# Builds the signed Android app into app/leer.apk.
# Needs Java 21 and the Android SDK (~/.leer-android/setup.sh installs both under ~/.leer-android).
# The signing key lives in ~/.leer-keystore. KEEP A COPY OF THAT FOLDER: without it, phones that
# already have the app cannot install an update, only a fresh copy after uninstalling.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ ! -f "$ROOT/deploy/.env" ] || . "$ROOT/deploy/.env"
TOOLS="${LEER_ANDROID_TOOLS:-$HOME/.leer-android}"
export JAVA_HOME="${JAVA_HOME:-$TOOLS/jdk}" ANDROID_HOME="${ANDROID_HOME:-$TOOLS/sdk}"
export PATH="$JAVA_HOME/bin:$PATH"
KEYS="$HOME/.leer-keystore"
STORE="$KEYS/leer.jks"
PASSFILE="$KEYS/password"

if [ ! -f "$STORE" ]; then
  echo "› Creando la clave de firma en $KEYS (guarda una copia de esa carpeta)"
  mkdir -p "$KEYS" && chmod 700 "$KEYS"
  (umask 077 && head -c 24 /dev/urandom | base64 | tr -d '/+=' > "$PASSFILE")
  keytool -genkeypair -keystore "$STORE" -storepass "$(cat "$PASSFILE")" -alias leer \
    -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Leer" >/dev/null
  chmod 600 "$STORE"
fi

cd "$ROOT/app"
echo "› Compilando la app para Android"
VITE_LEER_SERVER="${LEER_URL:-}" LEER_TARGET=android npm run build >/dev/null
[ -d android ] || npx cap add android
[ -f android/app/build.gradle ] || { echo 'No se ha podido crear el proyecto de Android' >&2; exit 1; }
npx cap sync android

# Version code from the date, so every build installs over the previous one.
# A phone only updates an installed app when this name stays the same.
[ -z "${LEER_ANDROID_ID:-}" ] || sed -i -E "s/applicationId \"[^\"]*\"/applicationId \"$LEER_ANDROID_ID\"/" android/app/build.gradle
CODE="$(date +%y%m%d%H)"
sed -i -E "s/versionCode [0-9]+/versionCode $CODE/; s/versionName \"[^\"]*\"/versionName \"$(date +%Y.%m.%d)\"/" android/app/build.gradle
node "$ROOT/deploy/android-art.mjs" "$ROOT/app"

echo "› Empaquetando"
(cd android && ./gradlew --no-daemon -q assembleRelease)
UNSIGNED="android/app/build/outputs/apk/release/app-release-unsigned.apk"
BT="$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)"
"$BT/zipalign" -f 4 "$UNSIGNED" leer-aligned.apk
"$BT/apksigner" sign --ks "$STORE" --ks-key-alias leer --ks-pass "file:$PASSFILE" --out leer.apk leer-aligned.apk
rm -f leer-aligned.apk leer.apk.idsig
"$BT/apksigner" verify leer.apk >/dev/null 2>&1 || { echo "La firma del APK no es válida" >&2; exit 1; }
echo "Hecho: $ROOT/app/leer.apk ($(du -h leer.apk | cut -f1))"
