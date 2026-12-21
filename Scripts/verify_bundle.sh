#!/bin/bash
# Derlenmiş Copiator.app paketinin içeriğini denetler: arm64 uygulama ve rsync ikilisi, rsync'in yalnızca sistem
# kütüphanelerine bağlı olması, güncelleyici betikleri, lisans dosyaları, dil dosyaları ve imza.
#
# Kullanım: verify_bundle.sh [Copiator.app]   (varsayılan: build/Copiator.app)
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/Copiator.app}"
FAILURES=0

fail() { echo "✘ $1" >&2; FAILURES=$((FAILURES + 1)); }
check_file() { [ -f "$1" ] || fail "Eksik: ${1#"$APP/"}"; }
arm64_only() {
  local archs
  archs="$(lipo -archs "$1" 2>/dev/null)"
  [ "$archs" = "arm64" ] || fail "Yalnızca arm64 değil ($archs): ${1#"$APP/"}"
}

[ -d "$APP" ] || { echo "✘ Paket bulunamadı: $APP" >&2; exit 1; }

for binary in Copiator rsync; do
  if [ -x "$APP/Contents/MacOS/$binary" ]; then arm64_only "$APP/Contents/MacOS/$binary"; else fail "Eksik ya da çalıştırılamaz: Contents/MacOS/$binary"; fi
done
if [ -x "$APP/Contents/MacOS/rsync" ]; then
  while IFS= read -r dep; do
    [[ "$dep" == /usr/lib/* ]] || fail "rsync sistem dışı bir kütüphaneye bağlı: $dep"
  done < <(otool -L -arch arm64 "$APP/Contents/MacOS/rsync" | awk '$0 !~ /:$/ && $1 ~ /^\// { print $1 }' | sort -u)
  "$APP/Contents/MacOS/rsync" --version 2>/dev/null | head -1 | grep -q "rsync  version" || fail "Paketteki rsync çalışmıyor"
fi
for file in update-rsync.sh build-rsync.sh Copiator-License.txt rsync-License.txt Third-Party-Notices.txt rsync-SOURCE.txt AppIcon.icns; do
  check_file "$APP/Contents/Resources/$file"
done
for LPROJ in "$ROOT/Resources/"*.lproj; do
  for FILE in "$LPROJ"/*.strings; do
    check_file "$APP/Contents/Resources/$(basename "$LPROJ")/$(basename "$FILE")"
  done
done
grep -q "GNU GENERAL PUBLIC LICENSE" "$APP/Contents/Resources/Copiator-License.txt" 2>/dev/null || fail "Copiator lisansı GPL metni değil"
# Kestirmeler (App Intents): eylemler ve Siri ifadeleri meta veride bulunmalı.
# Kestirmeler eylemleri: macOS, Takım Kimliği olmayan (ad-hoc) imzanın eylem bağlantısını reddeder. Böyle bir pakette meta
# veri bulunmamalı (eylemler Kestirmeler'de görünür ama çalışmazdı); Takım Kimliği olan pakette bulunmalıdır.
ACTIONS="$APP/Contents/Resources/Metadata.appintents/extract.actionsdata"
TEAM_ID="$(codesign -dv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
if [ -z "$TEAM_ID" ] || [ "$TEAM_ID" = "not set" ]; then
  [ ! -e "$APP/Contents/Resources/Metadata.appintents" ] || fail "Ad-hoc imzalı pakette Kestirmeler meta verisi var (eylemler görünür ama çalışmaz)"
elif [ -f "$ACTIONS" ]; then
  for action in RunJobIntent RunRoutineIntent RunRoutineOnFilesIntent PauseAllJobsIntent ResumeAllJobsIntent; do
    grep -q "\"$action\"" "$ACTIONS" || fail "Kestirmeler meta verisinde eksik eylem: $action"
  done
  grep -q '"autoShortcuts"' "$ACTIONS" || fail "Kestirmeler meta verisinde Siri ifadeleri yok"
else
  fail "Eksik: Contents/Resources/Metadata.appintents"
fi

codesign --verify --deep --strict "$APP" 2>/dev/null || fail "İmza doğrulanamadı"
# Sertleştirilmiş çalışma zamanı: uygulamanın ve rsync'in imzasında "runtime" bayrağı bulunmalı.
for signed in "$APP" "$APP/Contents/MacOS/rsync"; do
  codesign -d --verbose=2 "$signed" 2>&1 | awk '/^CodeDirectory .*flags=0x[0-9a-f]+\(([a-z-]+,)*runtime(,[a-z-]+)*\)/ { ok = 1 } END { exit ok ? 0 : 1 }' \
    || fail "Sertleştirilmiş çalışma zamanı kapalı: $signed"
done

if [ "$FAILURES" -gt 0 ]; then
  echo "✘ Paket denetimi başarısız: $FAILURES sorun." >&2
  exit 1
fi
echo "✓ Paket denetimi geçti: $APP"
