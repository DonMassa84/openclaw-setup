#!/usr/bin/env bash
set -Eeuo pipefail

echo "=== MORGEN FRÜH CHECKLIST ==="
date
echo

echo "=== 1) Run14 fertig? (adapter_model.safetensors) ==="
ADAPTER="$HOME/openclaw_training/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b/adapter_model.safetensors"
if ls "$ADAPTER" 2>/dev/null; then
  echo "✅ Run14 fertig — Migration kann starten"
else
  echo "❌ adapter_model.safetensors fehlt — Run14 läuft noch oder Pfad falsch"
  echo "Abbruch. Später erneut ausführen."
  exit 1
fi
echo

echo "=== 2) Run14 Prozess- und GPU-Status ==="
if pgrep -fa "train_run14|run14|lora.*qwen" > /dev/null 2>&1; then
  echo "⚠️ Run14-Prozess läuft noch:"
  pgrep -fa "train_run14|run14|lora.*qwen" | head -3
else
  echo "✅ Run14-Prozess beendet"
fi
nvidia-smi --query-gpu=temperature.gpu,utilization.gpu,memory.used --format=csv,noheader 2>/dev/null || true
echo

echo "=== 3) Timeshift-Snapshot vor Migration ==="
sudo timeshift --create --comments "vor_post_run14_migration_20260602"
echo "✅ Timeshift-Snapshot erstellt"
echo

echo "=== 4) HuggingFace .bak löschen (22G auf sda2 freigeben) ==="
BAK="$HOME/.cache/huggingface.bak_20260601_173839"
if [ -d "$BAK" ]; then
  echo "Vorherige Größe:"
  du -sh "$BAK"
  rm -rf "$BAK"
  echo "✅ .bak gelöscht — Platz auf sda2 freigegeben"
else
  echo "Keine .bak gefunden (entweder schon gelöscht oder nie angelegt)"
fi
echo

echo "=== 5) Post-Run14 Migration starten (interaktiv) ==="
if [ -x "$HOME/openclaw_training/scripts/post_run14_workflow.sh" ]; then
  echo "Starte: $HOME/openclaw_training/scripts/post_run14_workflow.sh"
  echo "Dieser Workflow prüft erneut Voraussetzungen und fragt dich mit ja/nein ab."
  bash "$HOME/openclaw_training/scripts/post_run14_workflow.sh"
else
  echo "❌ post_run14_workflow.sh nicht ausführbar oder fehlt:"
  echo "   $HOME/openclaw_training/scripts/post_run14_workflow.sh"
fi

echo
echo "=== MORGEN-FLOW DONE ==="
