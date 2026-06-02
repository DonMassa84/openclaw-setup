#!/usr/bin/env bash
# run14_completion_hook.sh
# Wird vom run14_auto_monitor aufgerufen sobald adapter_model.safetensors existiert.
# Aktion: Terminal-Notify + morgen_frueh_checklist.sh vorbereiten + /tmp/run14_done.log schreiben
set -Eeuo pipefail

ADAPTER="$HOME/openclaw_training/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b/adapter_model.safetensors"
DONE_FILE="/tmp/run14_done.log"
HOOK_LOG="$HOME/openclaw_training/logs/run14_completion_hook.log"
CHECKLIST="$HOME/openclaw_training/scripts/morgen_frueh_checklist.sh"
APIS_ENV="$HOME/.config/openclaw/apis.env"

TS="$(date '+%Y-%m-%d %H:%M:%S')"

# ── Abbruch wenn Adapter fehlt ─────────────────────────────────────────────
[ -f "$ADAPTER" ] || { echo "[$TS] Hook: Adapter fehlt — kein Lauf."; exit 0; }

# ── Abbruch wenn Hook schon ausgeführt ────────────────────────────────────
[ -f "$DONE_FILE" ] && grep -q "HOOK_DONE=1" "$DONE_FILE" && {
  echo "[$TS] Hook: bereits ausgeführt (HOOK_DONE=1)."
  exit 0
}

ADAPTER_SIZE="$(stat -c%s "$ADAPTER")"
echo "[$TS] Run14 ABGESCHLOSSEN — Adapter: $ADAPTER ($ADAPTER_SIZE Bytes)" | tee -a "$HOOK_LOG"

# ── Desktop-Benachrichtigung (falls DISPLAY gesetzt) ──────────────────────
if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
  notify-send -u critical -t 30000 \
    "Run14 FERTIG" \
    "adapter_model.safetensors vorhanden ($ADAPTER_SIZE B)\nJetzt: run_status_check.sh ausführen" \
    2>/dev/null || true
fi

# ── Discord-Webhook (wenn konfiguriert) ───────────────────────────────────
if [ -f "$APIS_ENV" ]; then
  # shellcheck source=/dev/null
  source "$APIS_ENV" 2>/dev/null || true
fi
WEBHOOK="${DISCORD_WEBHOOK_URL:-}"
if [ -n "$WEBHOOK" ] && [ "$WEBHOOK" != "LEER" ]; then
  PROGRESS="$(grep -E '[0-9]+%|\|[[:space:]]*[0-9]+/[0-9]+' \
    "$(ls -1t "$HOME/openclaw_training/logs"/run14_train_*.log 2>/dev/null | head -1)" \
    2>/dev/null | tail -1 || echo 'n/a')"
  curl -s -X POST "$WEBHOOK" \
    -H "Content-Type: application/json" \
    -d "{\"content\": \"**Run14 FERTIG** $(date '+%Y-%m-%d %H:%M')\nAdapter: \`$(basename "$ADAPTER")\` ($ADAPTER_SIZE B)\nLetzter Progress: \`${PROGRESS}\`\n\nNächste Schritte:\n\`\`\`\nbash ~/openclaw_training/scripts/run_status_check.sh\nbash ~/openclaw_training/scripts/morgen_frueh_checklist.sh\n\`\`\`\"}" \
    >> "$HOOK_LOG" 2>&1 || true
  echo "[$TS] Discord-Webhook gesendet (oder kein Webhook konfiguriert)." >> "$HOOK_LOG"
else
  echo "[$TS] Discord-Webhook: nicht konfiguriert — übersprungen." >> "$HOOK_LOG"
fi

# ── /tmp/run14_done.log mit HOOK_DONE markieren ───────────────────────────
{
  echo "DONE_AT=$TS"
  echo "ADAPTER=$ADAPTER"
  echo "ADAPTER_SIZE_BYTES=$ADAPTER_SIZE"
  echo "HOOK_DONE=1"
  echo "NEXT_STEP=bash $CHECKLIST"
} > "$DONE_FILE"

# ── Morgen-Checklist vorbereiten (Status-Datei anlegen) ───────────────────
echo "[$TS] Bereit für: bash $CHECKLIST" | tee -a "$HOOK_LOG"
echo ""
echo "════════════════════════════════════════"
echo "  Run14 FERTIG — Nächste Schritte:"
echo "  1. bash ~/openclaw_training/scripts/run_status_check.sh"
echo "  2. bash ~/openclaw_training/scripts/morgen_frueh_checklist.sh"
echo "  3. touch /tmp/migration_freigabe_ok"
echo "  4. bash ~/openclaw_training/scripts/post_run14_workflow.sh"
echo "════════════════════════════════════════"
