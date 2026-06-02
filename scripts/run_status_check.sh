#!/usr/bin/env bash
# run_status_check.sh — Systemstatus: Run14 + GPU + Watcher
# Erstellt: 2026-06-01 | Aktualisiert auf Basis heutiger Session

set -Eeuo pipefail

echo "=== RUN STATUS CHECK ==="
date
echo

echo "=== 1) Run14 — adapter vorhanden? ==="
ADAPTER="$HOME/openclaw_training/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b/adapter_model.safetensors"
if [ -f "$ADAPTER" ]; then
  echo "✅ adapter_model.safetensors: $(du -sh "$ADAPTER" | cut -f1)"
else
  echo "❌ fehlt — Run14 läuft noch oder abgebrochen"
fi
echo

echo "=== 2) Run14 Prozess ==="
TRAIN_PID=$(pgrep -af "train_lora_qwen_v14.py" 2>/dev/null | grep python | awk '{print $1}' | head -1 || true)
if [ -n "$TRAIN_PID" ]; then
  ps -p "$TRAIN_PID" -o pid,stat,etime,%cpu,%mem,cmd
else
  echo "✅ kein train_lora_qwen_v14.py Prozess aktiv"
fi
echo

echo "=== 3) GPU ==="
nvidia-smi --query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total,power.draw \
  --format=csv,noheader 2>/dev/null || echo "nvidia-smi nicht verfügbar"
echo

echo "=== 4) GPU Compute Apps ==="
nvidia-smi --query-compute-apps=pid,used_memory,name \
  --format=csv,noheader 2>/dev/null || echo "keine compute apps"
echo

echo "=== 5) tmux run14 (letzte 3 Zeilen) ==="
tmux capture-pane -t run14 -p -S -3 2>/dev/null || echo "tmux Session 'run14' nicht aktiv"
echo

echo "=== 6) Watcher-Prozesse ==="
ps aux | grep -E 'ocr_watcher|email_watcher|openai-mail|chatgpt_export|schatten_watch|discord_agent|wf034_gpu' \
  | grep -v grep | awk '{print $1, $8, $11, $12}' || echo "keine Watcher gefunden"
echo

echo "=== 7) Disk sda2 ==="
df -h /dev/sda2
echo

echo "=== 8) /tmp/run14_done.log ==="
cat /tmp/run14_done.log 2>/dev/null || echo "nicht vorhanden — Run14 noch nicht abgeschlossen"

echo
echo "=== DONE ==="
