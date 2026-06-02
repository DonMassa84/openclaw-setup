#!/usr/bin/env bash
# run14_post_workflow.sh
# Wird AUTOMATISCH gestartet sobald adapter_model.safetensors erscheint.
# Läuft in einem sichtbaren Terminal via systemd.path-Unit.
set -Eeuo pipefail

ADAPTER="$HOME/openclaw_training/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b/adapter_model.safetensors"
LOG="$HOME/openclaw_training/logs/run14_post_auto_$(date +%Y%m%d_%H%M%S).log"
APIS_ENV="$HOME/.config/openclaw/apis.env"
DONE_FLAG="/tmp/run14_post_auto_done"

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

echo "════════════════════════════════════════════════════════════"
echo "  RUN14 ABGESCHLOSSEN — AUTOMATISCHER POST-WORKFLOW"
echo "  $(date '+%Y-%m-%d %H:%M:%S')"
echo "════════════════════════════════════════════════════════════"
echo ""

# ── Idempotenz: nur einmal ausführen ─────────────────────────────────────
if [ -f "$DONE_FLAG" ]; then
  echo "[SKIP] Post-Workflow bereits ausgeführt ($DONE_FLAG existiert)."
  echo "       Löschen mit: rm $DONE_FLAG"
  sleep 5
  exit 0
fi

# ── Adapter prüfen ───────────────────────────────────────────────────────
if [ ! -f "$ADAPTER" ]; then
  echo "[FEHLER] adapter_model.safetensors fehlt — Abbruch."
  exit 1
fi

ADAPTER_SIZE="$(stat -c%s "$ADAPTER")"
echo "[OK] Adapter: $ADAPTER"
echo "[OK] Größe:   $(( ADAPTER_SIZE / 1024 / 1024 )) MB"
echo ""

# ── Desktop-Notification ─────────────────────────────────────────────────
notify-send -u critical -t 0 \
  "Run14 FERTIG" \
  "Adapter: $(( ADAPTER_SIZE / 1024 / 1024 )) MB\nPost-Workflow läuft im Terminal." \
  2>/dev/null || true

# ── Discord-Nachricht ────────────────────────────────────────────────────
source "$APIS_ENV" 2>/dev/null || true
WEBHOOK="${DISCORD_WEBHOOK_URL:-}"
if [ -n "$WEBHOOK" ]; then
  PROGRESS="$(grep -E '[0-9]+%|\|[[:space:]]*[0-9]+/[0-9]+' \
    "$(ls -1t "$HOME/openclaw_training/logs"/run14_train_*.log 2>/dev/null | head -1)" \
    2>/dev/null | tail -1 || echo 'n/a')"
  curl -s -X POST "$WEBHOOK" \
    -H "Content-Type: application/json" \
    -d "{\"content\": \"**Run14 FERTIG** $(date '+%Y-%m-%d %H:%M')\nAdapter: $(( ADAPTER_SIZE / 1024 / 1024 )) MB\nProgress: \`${PROGRESS}\`\n\nPost-Workflow läuft automatisch.\"}" \
    > /dev/null 2>&1 || true
  echo "[OK] Discord-Benachrichtigung gesendet."
else
  echo "[INFO] Kein Discord-Webhook konfiguriert."
fi
echo ""

# ── GPU-Status ───────────────────────────────────────────────────────────
echo "=== GPU-Status nach Training ==="
nvidia-smi --query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total \
  --format=csv,noheader 2>/dev/null || echo "nvidia-smi nicht verfügbar"
echo ""

# ── Disk-Status ──────────────────────────────────────────────────────────
echo "=== Disk-Status ==="
df -h /dev/sda2 /dev/nvme0n1p3 2>/dev/null | grep -v Filesystem
echo ""

# ── HuggingFace .bak löschen (22G freigeben) ─────────────────────────────
BAK="$HOME/.cache/huggingface.bak_20260601_173839"
if [ -d "$BAK" ]; then
  echo "=== HuggingFace .bak löschen ($(du -sh "$BAK" | cut -f1)) ==="
  rm -rf "$BAK"
  echo "[OK] $BAK gelöscht — Platz auf sda2 freigegeben."
  echo ""
fi

# ── run_status_check.sh ───────────────────────────────────────────────────
STATUS_SCRIPT="$HOME/openclaw_training/scripts/run_status_check.sh"
if [ -x "$STATUS_SCRIPT" ]; then
  echo "=== Run-Status-Check ==="
  bash "$STATUS_SCRIPT" || true
  echo ""
fi

# ── Done-Flag setzen ─────────────────────────────────────────────────────
touch "$DONE_FLAG"
echo "DONE_AT=$(date -Iseconds)" >> "$DONE_FLAG"
echo "ADAPTER=$ADAPTER" >> "$DONE_FLAG"
echo "LOG=$LOG" >> "$DONE_FLAG"

echo ""
echo "════════════════════════════════════════════════════════════"
echo "  AUTOMATISCHER TEIL ABGESCHLOSSEN"
echo "  Log: $LOG"
echo ""
echo "  NÄCHSTE SCHRITTE (manuell mit Freigabe):"
echo ""
echo "  1. Eval freigeben? Dann:"
echo "     bash ~/openclaw_training/scripts/morgen_frueh_checklist.sh"
echo ""
echo "  2. Migration starten? Dann:"
echo "     touch /tmp/migration_freigabe_ok"
echo "     bash ~/openclaw_training/scripts/post_run14_workflow.sh"
echo "════════════════════════════════════════════════════════════"
echo ""
read -r -t 120 -p "Enter zum Schließen (automatisch in 120s)..." || true
