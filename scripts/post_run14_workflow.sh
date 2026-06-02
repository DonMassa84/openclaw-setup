#!/usr/bin/env bash
set -Eeuo pipefail

REPORT_DIR="$HOME/openclaw_training/reports"
REPORT="$REPORT_DIR/post_run14_workflow_$(date +%Y%m%d_%H%M%S).txt"
mkdir -p "$REPORT_DIR"
exec > >(tee "$REPORT") 2>&1

echo "=== POST-RUN14 MIGRATIONS-WORKFLOW ==="
date
echo

# ============================================================
echo "=== VORAUSSETZUNGEN ==="
ABORT=0

echo -n "1. adapter_model.safetensors... "
ADAPTER_PATH="$HOME/openclaw_training/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b/adapter_model.safetensors"
if [ -f "$ADAPTER_PATH" ]; then
  echo "✅ vorhanden ($ADAPTER_PATH)"
else
  echo "❌ FEHLT — Run14 läuft noch oder Pfad falsch. ABBRUCH."
  echo "   Erwartet: $ADAPTER_PATH"
  ABORT=1
fi

echo -n "2. Run14 beendet... "
if pgrep -fa "train_run14|run14|lora.*qwen" > /dev/null 2>&1; then
  echo "❌ Run14-Prozess läuft noch ($(pgrep -fa 'train_run14|run14|lora.*qwen' | head -1)). ABBRUCH."
  ABORT=1
else
  echo "✅ kein Run14-Prozess aktiv"
fi

echo -n "3. Timeshift Snapshot... "
sudo timeshift --list 2>/dev/null | grep -q "No. " && echo "✅ vorhanden" || echo "⚠️  kein Snapshot — bitte manuell erstellen"

if [ "$ABORT" -eq 1 ]; then
  echo
  echo "❌ Voraussetzungen nicht erfüllt — Workflow wird nicht ausgeführt."
  echo "Warte auf Run14 (ETA ~03:30 Uhr) und starte dann erneut."
  exit 1
fi

echo
echo "✅ Alle Voraussetzungen OK — starte Migration"
echo
read -p "Bestätigung: Migration jetzt starten? (ja/nein): " CONFIRM
[ "$CONFIRM" = "ja" ] || { echo "Abgebrochen."; exit 0; }

# ============================================================
echo
echo "=== PHASE 1 — OLLAMA SYMLINK (56G frei auf sda2) ==="
echo "Manifest-Vergleich:"
diff \
  <(ls ~/.ollama/models/manifests/ 2>/dev/null | sort || echo "leer") \
  <(ls /media/schattenmacher/DATA/ollama_models/models/manifests/ 2>/dev/null | sort || echo "leer") \
  && OLLAMA_IDENTICAL=1 || OLLAMA_IDENTICAL=0

if [ "$OLLAMA_IDENTICAL" -eq 1 ]; then
  mv ~/.ollama ~/.ollama.bak_$(date +%Y%m%d_%H%M%S)
  ln -s /media/schattenmacher/DATA/ollama_models ~/.ollama
  ls -la ~/.ollama
  echo "✅ Ollama Symlink gesetzt — 56G auf sda2 frei"
else
  echo "⚠️  Unterschied gefunden — Ollama Symlink übersprungen, manuell prüfen"
fi

# ============================================================
echo
echo "=== PHASE 2 — OPENCLAW_TRAINING → HOME1 ==="
du -sh ~/openclaw_training
rsync -av --progress --exclude='*.log' \
  ~/openclaw_training/ \
  /media/schattenmacher/HOME1/openclaw_training/
echo "✅ rsync fertig — Original bleibt bis finale Freigabe"

# ============================================================
echo
echo "=== PHASE 3 — SHADOWMAKER v2-v8 ANZEIGEN ==="
echo "Kandidaten:"
find ~/openclaw_training -maxdepth 3 -name "shadowmaker_v[2-8]*" -type d 2>/dev/null || echo "keine gefunden"
echo
read -p "shadowmaker v2-v8 archivieren? (ja/nein): " SHADOW_CONFIRM
if [ "$SHADOW_CONFIRM" = "ja" ]; then
  mkdir -p /media/schattenmacher/DATA/archive/shadowmaker
  find ~/openclaw_training -maxdepth 3 -name "shadowmaker_v[2-8]*" -type d \
    -exec mv {} /media/schattenmacher/DATA/archive/shadowmaker/ \;
  echo "✅ shadowmaker v2-v8 archiviert"
else
  echo "Übersprungen"
fi

# ============================================================
echo
echo "=== PHASE 4 — PARTITION LABELS ==="
read -p "Labels umbenennen? (ja/nein): " LABEL_CONFIRM
if [ "$LABEL_CONFIRM" = "ja" ]; then
  sudo e2label /dev/sdb6 LINUX_OLD_ROOT && echo "✅ sdb6 → LINUX_OLD_ROOT"
  sudo e2label /dev/sdg1 AI_STORAGE     && echo "✅ sdg1 → AI_STORAGE"
  sudo e2label /dev/sdc1 SSD_EXT        && echo "✅ sdc1 → SSD_EXT"
  sudo ntfslabel /dev/sdb2 WIN_DATA     && echo "✅ sdb2 → WIN_DATA"
else
  echo "Übersprungen"
fi

# ============================================================
echo
echo "=== PHASE 5 — SMARTMONTOOLS + SYSSTAT ==="
sudo apt install smartmontools sysstat -y
sudo smartctl -H /dev/sda      | grep -E "result|Health"
sudo smartctl -H /dev/nvme0n1  | grep -E "result|Health"
sudo smartctl -a /dev/nvme0n1  | grep -E "Temperature|Wear|Hours|Error"

# ============================================================
echo
echo "=== PHASE 6 — SDH REPARIEREN ==="
sudo umount /media/schattenmacher/CAA9-512D 2>/dev/null || true
sudo fsck -a /dev/sdh && echo "✅ sdh repariert" || echo "⚠️ fsck meldet Fehler — manuell prüfen"

# ============================================================
echo
echo "=== PHASE 7 — ABSCHLUSS-REPORT ==="
echo "Speicher nach Migration:"
df -h --output=source,size,used,avail,pcent,target | grep -v tmpfs
echo
echo "Symlinks:"
ls -la ~/.ollama ~/.cache/huggingface
echo
echo "GPU Status:"
nvidia-smi --query-gpu=name,temperature.gpu,memory.used,utilization.gpu --format=csv,noheader 2>/dev/null || true
echo
echo "=== MIGRATION KOMPLETT ==="
echo "Report: $REPORT"
