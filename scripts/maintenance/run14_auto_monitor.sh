#!/usr/bin/env bash
set -Eeuo pipefail

BASE="$HOME/openclaw_training"
OUT="$BASE/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b"
LOGDIR="$BASE/logs"
DASHDATA="$BASE/dashboard/data"
REPORTDIR="$BASE/reports/run14"
STATUS_JSON="$DASHDATA/run14_status.json"
DONE_FILE="/tmp/run14_done.log"
FAILED_FILE="/tmp/run14_failed.log"
MONITOR_LOG="$LOGDIR/run14_auto_monitor.log"
SELF_REPORT="$REPORTDIR/run14_monitor_self_improve_latest.md"
SERVICE="openclaw-run14-train.service"

mkdir -p "$LOGDIR" "$DASHDATA" "$REPORTDIR"

TS="$(date -Iseconds)"
ACTIVE="$(systemctl --user is-active "$SERVICE" 2>/dev/null || true)"
LATEST_LOG="$(ls -1t "$LOGDIR"/run14_train_*.log 2>/dev/null | head -n 1 || true)"

GPU_USED=""
GPU_FREE=""
GPU_TEMP=""
GPU_UTIL=""

if command -v nvidia-smi >/dev/null 2>&1; then
  GPU_LINE="$(nvidia-smi --query-gpu=memory.used,memory.free,temperature.gpu,utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1 || true)"
  GPU_USED="$(echo "$GPU_LINE" | awk -F',' '{gsub(/ /,"",$1); print $1}')"
  GPU_FREE="$(echo "$GPU_LINE" | awk -F',' '{gsub(/ /,"",$2); print $2}')"
  GPU_TEMP="$(echo "$GPU_LINE" | awk -F',' '{gsub(/ /,"",$3); print $3}')"
  GPU_UTIL="$(echo "$GPU_LINE" | awk -F',' '{gsub(/ /,"",$4); print $4}')"
fi

LAST_PROGRESS=""
if [ -n "$LATEST_LOG" ] && [ -f "$LATEST_LOG" ]; then
  LAST_PROGRESS="$(grep -E '[0-9]+%|\|[[:space:]]*[0-9]+/[0-9]+' "$LATEST_LOG" | tail -n 1 || true)"
fi

ADAPTER="$OUT/adapter_model.safetensors"

export RUN14_TS="$TS"
export RUN14_SERVICE="$SERVICE"
export RUN14_ACTIVE="$ACTIVE"
export RUN14_LATEST_LOG="$LATEST_LOG"
export RUN14_OUT="$OUT"
export RUN14_ADAPTER="$ADAPTER"
export RUN14_GPU_USED="$GPU_USED"
export RUN14_GPU_FREE="$GPU_FREE"
export RUN14_GPU_TEMP="$GPU_TEMP"
export RUN14_GPU_UTIL="$GPU_UTIL"
export RUN14_LAST_PROGRESS="$LAST_PROGRESS"
export RUN14_STATUS_JSON="$STATUS_JSON"
export RUN14_DONE_FILE="$DONE_FILE"
export RUN14_FAILED_FILE="$FAILED_FILE"
export RUN14_SELF_REPORT="$SELF_REPORT"

python3 - <<'PY'
import json
import os
from pathlib import Path

ts = os.environ["RUN14_TS"]
service = os.environ["RUN14_SERVICE"]
active = os.environ["RUN14_ACTIVE"]
latest_log = os.environ["RUN14_LATEST_LOG"]
out_dir = Path(os.environ["RUN14_OUT"])
adapter = Path(os.environ["RUN14_ADAPTER"])
status_json = Path(os.environ["RUN14_STATUS_JSON"])
done_file = Path(os.environ["RUN14_DONE_FILE"])
failed_file = Path(os.environ["RUN14_FAILED_FILE"])
self_report = Path(os.environ["RUN14_SELF_REPORT"])

adapter_exists = adapter.exists()
adapter_size = adapter.stat().st_size if adapter_exists else 0

if active != "active" and adapter_exists:
    status = "completed"
elif active != "active" and not adapter_exists:
    status = "stopped_without_adapter"
else:
    status = "running"

gpu = {
    "memory_used_mb": os.environ.get("RUN14_GPU_USED", ""),
    "memory_free_mb": os.environ.get("RUN14_GPU_FREE", ""),
    "temperature_c": os.environ.get("RUN14_GPU_TEMP", ""),
    "utilization_pct": os.environ.get("RUN14_GPU_UTIL", "")
}

last_progress = os.environ.get("RUN14_LAST_PROGRESS", "")

recommendations = []
risk = "low"

if status == "running":
    recommendations.append("Run14 läuft. Keine schweren Paralleljobs starten.")
    recommendations.append("Alle 30–60 Minuten prüfen reicht.")
elif status == "completed":
    recommendations.append("Adapter vorhanden. Nächstes Signal: Run14 fertig, Eval freigeben.")
elif status == "stopped_without_adapter":
    risk = "high"
    recommendations.append("Service ist nicht aktiv und Adapter fehlt. Log prüfen, kein Neustart ohne Ursachenanalyse.")
    recommendations.append("journalctl --user -u openclaw-run14-train.service -n 160 --no-pager")
    recommendations.append(f"tail -n 200 {latest_log}")

try:
    temp = int(gpu["temperature_c"] or "0")
    if temp >= 84:
        risk = "high"
        recommendations.append("GPU-Temperatur kritisch. Luftstrom prüfen, keine Zusatzlast.")
    elif temp >= 80:
        risk = "medium"
        recommendations.append("GPU-Temperatur erhöht. Keine Zusatzlast starten.")
except Exception:
    pass

data = {
    "generated_at": ts,
    "service": service,
    "active": active,
    "status": status,
    "risk": risk,
    "latest_log": latest_log,
    "output_dir": str(out_dir),
    "adapter": str(adapter),
    "adapter_exists": adapter_exists,
    "adapter_size_bytes": adapter_size,
    "gpu": gpu,
    "last_progress": last_progress,
    "recommendations": recommendations
}

status_json.parent.mkdir(parents=True, exist_ok=True)
status_json.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")

self_report.parent.mkdir(parents=True, exist_ok=True)
self_report.write_text(
    "# Run14 Monitor Self-Improve Report\n\n"
    f"Generated: {ts}\n\n"
    f"Status: **{status}**\n\n"
    f"Risk: **{risk}**\n\n"
    "## Progress\n\n"
    f"```text\n{last_progress or 'no progress line found'}\n```\n\n"
    "## GPU\n\n"
    f"```json\n{json.dumps(gpu, indent=2, ensure_ascii=False)}\n```\n\n"
    "## Recommendations\n\n"
    + "\n".join(f"- {x}" for x in recommendations)
    + "\n\n## Safety Rules\n\n"
    "- kein Git-Push während Run14\n"
    "- kein zweites Training\n"
    "- kein Docker-Rebuild\n"
    "- kein RAG-Reindex\n"
    "- kein OCR-Massenlauf\n"
    "- kein automatisches Eval\n",
    encoding="utf-8"
)

if status == "completed":
    done_file.write_text(
        f"DONE_AT={ts}\nSERVICE={service}\nADAPTER={adapter}\nADAPTER_SIZE_BYTES={adapter_size}\nLATEST_LOG={latest_log}\nSTATUS_JSON={status_json}\n",
        encoding="utf-8"
    )

if status == "stopped_without_adapter":
    failed_file.write_text(
        f"FAILED_AT={ts}\nSERVICE={service}\nREASON=service_inactive_but_adapter_missing\nLATEST_LOG={latest_log}\nSTATUS_JSON={status_json}\n",
        encoding="utf-8"
    )

print(f"OK: {status_json}")
print(status_json.read_text(encoding="utf-8"))
print(f"OK: {self_report}")
PY

{
  echo "[$TS] active=$ACTIVE gpu_used=${GPU_USED}MB gpu_free=${GPU_FREE}MB temp=${GPU_TEMP}C util=${GPU_UTIL}% progress=${LAST_PROGRESS:-none}"
} >> "$MONITOR_LOG"

# ── Completion Hook: wenn Adapter da + noch nicht ausgelöst ───────────────
HOOK="$BASE/scripts/maintenance/run14_completion_hook.sh"
ADAPTER_FILE="$OUT/adapter_model.safetensors"
if [ -f "$ADAPTER_FILE" ] && [ -f "$HOOK" ]; then
  if ! grep -q "HOOK_DONE=1" "$DONE_FILE" 2>/dev/null; then
    bash "$HOOK" >> "$MONITOR_LOG" 2>&1 || true
  fi
fi
