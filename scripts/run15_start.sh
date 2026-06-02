#!/usr/bin/env bash
# run15_start.sh — Run15 Startscript mit Sicherheitschecks
# Ausführen: bash ~/openclaw_training/scripts/run15_start.sh
set -Eeuo pipefail

BASE="$HOME/openclaw_training/modules/usb-llm-data-pipeline"
DATA="$HOME/usb-llm-data-pipeline/data/processed/run15_training_data.jsonl"
SCRIPT="$BASE/train_lora_qwen_v15.py"
OUTPUT="$BASE/lora-output-qwen-v15-7b"
LOG="$HOME/openclaw_training/logs/run15_train_$(date +%Y%m%d_%H%M%S).log"
FLAG="/tmp/run15_freigabe_ok"
RUN14_ADAPTER="$BASE/lora-output-qwen-v14-7b/adapter_model.safetensors"

echo "========================================"
echo " Run15 Startcheck — $(date '+%d.%m.%Y %H:%M')"
echo "========================================"
echo ""

# ── Check 1: Freigabe-Flag ────────────────────────────────────────────────────
if [ ! -f "$FLAG" ]; then
  echo "FEHLER: Freigabe fehlt."
  echo "  Erst: touch /tmp/run15_freigabe_ok"
  echo "  Dann erneut: bash run15_start.sh"
  exit 1
fi
echo "✅ Freigabe: $FLAG vorhanden"

# ── Check 2: Run14 abgeschlossen ─────────────────────────────────────────────
if [ ! -f "$RUN14_ADAPTER" ]; then
  echo "FEHLER: Run14 adapter_model.safetensors fehlt — Run14 noch nicht abgeschlossen?"
  echo "  Pfad: $RUN14_ADAPTER"
  exit 1
fi
echo "✅ Run14 Adapter: vorhanden"

# ── Check 3: Kein laufendes Training ─────────────────────────────────────────
if pgrep -fa "train_lora_qwen" > /dev/null 2>&1; then
  echo "FEHLER: Anderes Training läuft noch:"
  pgrep -fa "train_lora_qwen" | head -3
  echo "  Abwarten oder manuell prüfen."
  exit 1
fi
echo "✅ Kein laufendes Training"

# ── Check 4: GPU frei ────────────────────────────────────────────────────────
GPU_UTIL=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader 2>/dev/null | tr -d ' %' || echo "0")
if [ "$GPU_UTIL" -gt 20 ]; then
  echo "WARNUNG: GPU noch bei ${GPU_UTIL}% Auslastung — warte kurz"
  sleep 30
  GPU_UTIL=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader 2>/dev/null | tr -d ' %' || echo "0")
  if [ "$GPU_UTIL" -gt 20 ]; then
    echo "FEHLER: GPU immer noch bei ${GPU_UTIL}% — Training nicht starten"
    exit 1
  fi
fi
echo "✅ GPU: ${GPU_UTIL}% — bereit"

# ── Check 5: Datendatei vorhanden ────────────────────────────────────────────
if [ ! -f "$DATA" ]; then
  echo "FEHLER: Trainingsdaten fehlen: $DATA"
  exit 1
fi
LINES=$(wc -l < "$DATA")
echo "✅ Daten: $DATA ($LINES Einträge)"

# ── Check 6: Output-Ordner nicht bereits befüllt ─────────────────────────────
if [ -f "$OUTPUT/adapter_model.safetensors" ]; then
  echo "WARNUNG: $OUTPUT/adapter_model.safetensors existiert bereits!"
  read -rp "  Überschreiben? (yes/no): " CONFIRM
  if [[ "${CONFIRM,,}" != "yes" ]]; then
    echo "  [ABBRUCH] Nicht bestätigt."
    exit 1
  fi
fi

# ── Timeshift-Snapshot vor Start ─────────────────────────────────────────────
echo ""
echo "── Timeshift-Snapshot vor Run15 ──"
sudo timeshift --create --comments "vor_run15_training_$(date +%Y%m%d_%H%M)" \
  || echo "  WARNUNG: Timeshift fehlgeschlagen — Training trotzdem fortsetzen?"

# ── Start ─────────────────────────────────────────────────────────────────────
echo ""
echo "========================================"
echo " Run15 STARTET"
echo " Log: $LOG"
echo " ETA: ~12h (1888 Samples × 4 Epochs, RTX 3060)"
echo "========================================"
echo ""

# tmux session für Run15
SESSION="run15"
if tmux has-session -t "$SESSION" 2>/dev/null; then
  echo "FEHLER: tmux session '$SESSION' existiert bereits"
  exit 1
fi

tmux new-session -d -s "$SESSION" -x 220 -y 50
tmux send-keys -t "$SESSION" \
  "cd '$BASE' && /home/schattenmacher/llm_env/bin/python3 '$SCRIPT' 2>&1 | tee '$LOG'" \
  Enter

echo "✅ Run15 gestartet in tmux session '$SESSION'"
echo "   Beobachten: tmux attach -t run15"
echo "   Status:     tmux capture-pane -t run15 -p | tail -5"
