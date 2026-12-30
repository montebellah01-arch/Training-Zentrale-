#!/bin/bash
# Stop-Hook: Führt "swift test" aus, wenn sich die Logik seit dem letzten Lauf geändert hat.
# Bei Fehlern bekommt Claude die Ausgabe und arbeitet einmal weiter.
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
eingabe=$(cat)
melden() { jq -n --arg m "$1" '{systemMessage: $m}'; }

stand=$(find Core Tests Package.swift -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum)
merker=.build/logik-tests.stand
[ "$(cat "$merker" 2>/dev/null)" = "$stand" ] && exit 0
mkdir -p .build

if ! command -v swift >/dev/null; then
  echo "$stand" >"$merker"
  melden "Logik-Tests nicht gelaufen: Swift ist hier nicht installiert."
  exit 0
fi

if ausgabe=$(swift test 2>&1); then
  echo "$stand" >"$merker"
  melden "Logik-Tests bestanden."
  exit 0
fi

if [ "$(jq -r '.stop_hook_active // false' <<<"$eingabe")" = true ]; then
  melden "Logik-Tests schlagen weiterhin fehl."
  exit 0
fi
{
  echo "swift test ist fehlgeschlagen. Ursache beheben, keine Tests abschalten oder löschen."
  grep -E 'error:|Executed' <<<"$ausgabe" | head -30
  echo "--- Ende der Ausgabe ---"
  tail -20 <<<"$ausgabe"
} >&2
exit 2
