#!/usr/bin/env python3
# ── run14_dashboard.py ────────────────────────────────────────────────────────
# Live-Dashboard für Run14 LoRA-Training
#
# Zeigt:  GPU Temp / Auslastung / Watt | Step-Fortschritt | ETA | Alerts
# Liest:  ~/openclaw_training/logs/run14_train_*.log  (neueste Datei)
#         nvidia-smi (live, alle REFRESH_S Sekunden)
# Alerts: notify-send (Desktop) + discord_send.sh (Discord)
#
# Alarm-Schwellen:
#   GPU Temp > ALERT_TEMP_C       → KRITISCH
#   s/it   > ALERT_STEP_SLOW_S   → Step zu langsam
#   s/it   < ALERT_STEP_FAST_S   → Step zu schnell (OOM/crash?)
#   Prozess PID nicht mehr aktiv → ABSCHLUSS oder ABSTURZ
#
# Starten:
#   python3 ~/openclaw_training/scripts/run14_dashboard.py
#   python3 ~/openclaw_training/scripts/run14_dashboard.py --no-discord
#   python3 ~/openclaw_training/scripts/run14_dashboard.py --refresh 30
# ─────────────────────────────────────────────────────────────────────────────
import os
import re
import sys
import glob
import time
import shutil
import signal
import argparse
import subprocess
from pathlib import Path
from datetime import datetime, timedelta
from collections import deque

# ── Konfiguration ─────────────────────────────────────────────────────────────
STEPS_TOTAL       = 504
def _find_train_pid() -> int:
    """Dynamisch: PID des laufenden LoRA-Trainings ermitteln."""
    try:
        out = subprocess.check_output(
            ["pgrep", "-f", "train_lora_qwen_v14"], text=True, timeout=3
        ).strip()
        pids = [int(p) for p in out.splitlines() if p.strip()]
        return pids[0] if pids else 0
    except Exception:
        return 0

TRAIN_PID = _find_train_pid() or 91964
LOG_GLOB          = str(Path.home() / "openclaw_training/logs/run14_train_*.log")
ADAPTER_PATH      = Path.home() / "openclaw_training/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b/adapter_model.safetensors"
DISCORD_SCRIPT    = str(Path.home() / "openclaw_training/scripts/discord_send.sh")

REFRESH_S         = 20          # Sekunden zwischen Dashboard-Updates
ALERT_TEMP_C      = 87          # °C Grenze für Temp-Alert
ALERT_STEP_SLOW_S = 110         # s/it: langsamer als Baseline+25%
ALERT_STEP_FAST_S = 60          # s/it: schneller als Minimum → Crash-Indikator
ALERT_COOLDOWN_S  = 600         # Sekunden zwischen gleichen Alerts (kein Spam)

# Referenz-Werte aus Log (Steps 1–159 beobachtet)
BASELINE_STEP_S   = 84.0        # mittlere s/it Baseline
SPEED_HISTORY     = 10          # letzten N Steps für gleitenden Durchschnitt

# ── State ─────────────────────────────────────────────────────────────────────
last_alert: dict[str, float] = {}
speed_history: deque = deque(maxlen=SPEED_HISTORY)
known_step: int = 0
prev_step_for_alert: int = 0

# ── Hilfsfunktionen ───────────────────────────────────────────────────────────
def clear():
    os.system("clear")

def color(text: str, code: str) -> str:
    return f"\033[{code}m{text}\033[0m"

# ── Purple Design System ──────────────────────────────────────────────────────
def purple(t):     return color(t, "35")        # Violet
def bpurple(t):    return color(t, "1;35")      # Bold Violet
def magenta(t):    return color(t, "95")        # Bright Magenta / Accent
def indigo(t):     return color(t, "34")        # Indigo (mapped to blue)
def green(t):      return color(t, "92")        # Bright Green (Success)
def yellow(t):     return color(t, "93")        # Bright Yellow (Warn)
def red(t):        return color(t, "91")        # Bright Red (Error)
def cyan(t):       return color(t, "96")        # Bright Cyan (Info)
def muted(t):      return color(t, "2;35")      # Dim Purple (Muted)
def bold(t):       return color(t, "1")
def dim(t):        return color(t, "2")

def bar(pct: float, width: int = 36) -> str:
    """Fortschrittsbalken in Purple-Tönen."""
    filled = int(width * pct / 100)
    fill   = "█" * filled
    empty  = "░" * (width - filled)
    if pct >= 90:
        return red(fill) + dim(empty)
    elif pct >= 75:
        return yellow(fill) + dim(empty)
    elif pct >= 40:
        return purple(fill) + dim(empty)
    return magenta(fill) + dim(empty)

def progress_bar(step: int, total: int, width: int = 48) -> str:
    pct    = step / total * 100 if total else 0
    filled = int(width * step / total) if total else 0
    fill   = "█" * filled
    empty  = "░" * (width - filled)
    col    = magenta if pct >= 80 else purple
    return f"{col(fill)}{dim(empty)} {bpurple(f'{pct:5.1f}%')}"

def pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except (ProcessLookupError, PermissionError):
        return False

# ── nvidia-smi ────────────────────────────────────────────────────────────────
def get_gpu() -> dict:
    try:
        out = subprocess.check_output(
            ["nvidia-smi",
             "--query-gpu=temperature.gpu,utilization.gpu,power.draw,memory.used,memory.total",
             "--format=csv,noheader,nounits"],
            timeout=5, text=True
        ).strip()
        parts = [p.strip() for p in out.split(",")]
        return {
            "temp":    float(parts[0]),
            "util":    float(parts[1]),
            "power":   float(parts[2]),
            "mem_used": float(parts[3]),
            "mem_total": float(parts[4]),
        }
    except Exception:
        return {"temp": 0, "util": 0, "power": 0, "mem_used": 0, "mem_total": 1}

# ── Log-Parser ────────────────────────────────────────────────────────────────
# tqdm-Format: " 31%|███▏      | 157/504 [3:39:14<8:23:47, 87.11s/it]"
TQDM_RE = re.compile(
    r"\s*(\d+)%\|[^|]*\|\s*(\d+)/(\d+)\s+\[(\d+:\d+:\d+)<(\S+),\s+([\d.]+)s/it\]"
)

def parse_log(log_path: str) -> dict | None:
    """Liest das Log rückwärts und gibt letzten gültigen tqdm-Eintrag zurück."""
    try:
        # Effizienter: nur letzte 8KB lesen
        with open(log_path, "rb") as f:
            f.seek(0, 2)
            size = f.tell()
            f.seek(max(0, size - 8192))
            chunk = f.read().decode("utf-8", errors="ignore")

        best = None
        for m in TQDM_RE.finditer(chunk):
            pct, step, total, elapsed, remaining, step_s = m.groups()
            best = {
                "pct":       int(pct),
                "step":      int(step),
                "total":     int(total),
                "elapsed":   elapsed,
                "remaining": remaining,
                "step_s":    float(step_s),
            }
        return best
    except Exception:
        return None

def find_latest_log() -> str | None:
    logs = sorted(glob.glob(LOG_GLOB), key=os.path.getmtime, reverse=True)
    return logs[0] if logs else None

def parse_remaining(remaining_str: str) -> int:
    """'8:23:47' → Sekunden"""
    parts = remaining_str.replace("<", "").split(":")
    try:
        if len(parts) == 3:
            return int(parts[0]) * 3600 + int(parts[1]) * 60 + int(float(parts[2]))
        elif len(parts) == 2:
            return int(parts[0]) * 60 + int(float(parts[1]))
    except Exception:
        pass
    return 0

# ── Benachrichtigungen ────────────────────────────────────────────────────────
def can_alert(key: str) -> bool:
    now = time.time()
    if now - last_alert.get(key, 0) > ALERT_COOLDOWN_S:
        last_alert[key] = now
        return True
    return False

def notify_desktop(title: str, msg: str, urgency: str = "normal"):
    try:
        subprocess.run(
            ["notify-send", "-u", urgency, "-t", "10000", f"Run14: {title}", msg],
            timeout=5, check=False
        )
    except Exception:
        pass

def notify_discord(msg: str, use_discord: bool):
    if not use_discord:
        return
    if not os.path.exists(DISCORD_SCRIPT):
        return
    try:
        subprocess.run(
            ["bash", DISCORD_SCRIPT, msg],
            timeout=15, check=False,
            capture_output=True
        )
    except Exception:
        pass

def check_alerts(gpu: dict, log_data: dict | None, alive: bool, use_discord: bool):
    alerts = []

    # GPU Temperatur
    if gpu["temp"] >= ALERT_TEMP_C:
        key = "temp_critical"
        if can_alert(key):
            msg = f"⚠️ GPU TEMP KRITISCH: {gpu['temp']:.0f}°C (Limit: {ALERT_TEMP_C}°C)"
            alerts.append((key, msg, "critical"))

    # Step-Geschwindigkeit (aus gleitendem Durchschnitt)
    if speed_history and log_data:
        avg_speed = sum(speed_history) / len(speed_history)
        if avg_speed > ALERT_STEP_SLOW_S:
            key = "step_slow"
            if can_alert(key):
                msg = f"🐢 Schritte verlangsamt: ⌀{avg_speed:.1f}s/it (Baseline: {BASELINE_STEP_S}s/it)"
                alerts.append((key, msg, "normal"))
        elif avg_speed < ALERT_STEP_FAST_S:
            key = "step_fast"
            if can_alert(key):
                msg = f"⚡ Schritte ungewöhnlich schnell: ⌀{avg_speed:.1f}s/it — Crash/OOM?"
                alerts.append((key, msg, "critical"))

    # Prozess nicht mehr aktiv
    if not alive:
        adapter_ok = ADAPTER_PATH.exists() and ADAPTER_PATH.stat().st_size > 1_000_000
        if adapter_ok:
            key = "run_done"
            if can_alert(key):
                msg = f"✅ Run14 ABGESCHLOSSEN! Adapter bereit: {ADAPTER_PATH}"
                alerts.append((key, msg, "normal"))
                notify_desktop("Run14 fertig!", "adapter_model.safetensors bereit. Migration starten.", "normal")
                notify_discord(f"🎉 Run14 FERTIG! Adapter: {ADAPTER_PATH.stat().st_size//1024//1024}MB vorhanden.\nbash ~/openclaw_training/scripts/morgen_frueh_checklist.sh", use_discord)
        else:
            key = "run_crash"
            if can_alert(key):
                msg = f"❌ Run14 PROZESS TOT — kein Adapter! PID {TRAIN_PID} nicht aktiv."
                alerts.append((key, msg, "critical"))
                notify_desktop("Run14 ABGESTÜRZT?", msg, "critical")
                notify_discord(f"🚨 Run14 PID {TRAIN_PID} nicht mehr aktiv — kein Adapter gefunden!", use_discord)

    # Desktop + Discord für Speed-Alerts
    for key, msg, urgency in alerts:
        if key not in ("run_done", "run_crash"):  # diese wurden oben schon gesendet
            notify_desktop(key.replace("_", " ").title(), msg, urgency)
            notify_discord(msg, use_discord)

    return alerts

# ── Dashboard-Render ──────────────────────────────────────────────────────────
def section(title: str, icon: str, term_w: int) -> str:
    label = f"  {icon}  {title}  "
    line  = "─" * max(0, term_w - len(label) - 2)
    return bpurple(f"\n  {icon} ") + magenta(title) + dim(f"  {'─'*min(40,term_w-len(title)-8)}")

def render(gpu: dict, log_data: dict | None, alive: bool, alerts: list, log_path: str | None, args):
    clear()
    now    = datetime.now().strftime("%a %d.%m.%Y  %H:%M:%S")
    term_w = shutil.get_terminal_size((100, 30)).columns
    W      = min(term_w, 100)

    # ── Header ────────────────────────────────────────────────────────────────
    print()
    print(bpurple("  ╔" + "═"*(W-4) + "╗"))
    title_line = f"  ◈  OPENCLAW · RUN14 LIVE DASHBOARD  │  {now}"
    pad = W - 4 - len(title_line) + 2
    print(bpurple("  ║") + magenta(title_line) + " "*max(0,pad) + bpurple(" ║"))
    sub_line = f"  Shadowmaker · Daniel Massa · KI-Infrastruktur  │  Refresh: {args.refresh}s"
    pad2 = W - 4 - len(sub_line) + 2
    print(bpurple("  ║") + muted(sub_line) + " "*max(0,pad2) + bpurple(" ║"))
    print(bpurple("  ╚" + "═"*(W-4) + "╝"))

    # ── GPU Block ──────────────────────────────────────────────────────────────
    temp     = gpu["temp"]
    util     = gpu["util"]
    power    = gpu["power"]
    vram_pct = gpu["mem_used"] / gpu["mem_total"] * 100 if gpu["mem_total"] else 0

    temp_col  = red(f"{temp:.0f}°C") if temp >= ALERT_TEMP_C else (yellow(f"{temp:.0f}°C") if temp >= 80 else green(f"{temp:.0f}°C"))
    util_col  = red(f"{util:.0f}%")  if util >= 99             else (yellow(f"{util:.0f}%")  if util >= 90  else green(f"{util:.0f}%"))
    power_col = yellow(f"{power:.0f}W") if power >= 160        else green(f"{power:.0f}W")

    print(section("GPU", "▸", W))
    print(f"  {muted('Temperatur')}  {temp_col:<18}  {bar(temp, 36)}")
    print(f"  {muted('Auslastung')}  {util_col:<18}  {bar(util, 36)}")
    print(f"  {muted('Leistung  ')}  {power_col}")
    vram_str = f"{gpu['mem_used']:.0f}/{gpu['mem_total']:.0f} MiB"
    print(f"  {muted('VRAM      ')}  {cyan(vram_str):<18}  {bar(vram_pct, 36)}")

    # ── Training Block ─────────────────────────────────────────────────────────
    print(section("TRAINING", "▸", W))
    if log_data:
        step   = log_data["step"]
        total  = log_data["total"]
        step_s = log_data["step_s"]

        speed_history.append(step_s)
        avg_speed = sum(speed_history) / len(speed_history)

        remaining_s = parse_remaining(log_data["remaining"])
        eta = datetime.now() + timedelta(seconds=remaining_s)

        epoch         = ((step - 1) // 125) + 1 if step > 0 else 1
        step_in_epoch = ((step - 1) % 125) + 1  if step > 0 else 0

        speed_col = (red    if step_s > ALERT_STEP_SLOW_S or step_s < ALERT_STEP_FAST_S else
                     yellow if step_s > BASELINE_STEP_S * 1.1 else green)(f"{step_s:.1f}s/it")

        print(f"  {muted('Fortschritt')}  {progress_bar(step, total)}  {dim(f'{step}/{total}')}")
        print(f"  {muted('Epoche     ')}  {purple(f'Epoche {epoch}/4')}  {dim(f'(Step {step_in_epoch}/125)')}")
        print(f"  {muted('Elapsed    ')}  {dim(log_data['elapsed'])}")
        print(f"  {muted('Verbleibend')}  {yellow(log_data['remaining'].replace('<',''))}")
        print(f"  {muted('ETA        ')}  {bpurple(eta.strftime('%a %d.%m.  %H:%M Uhr'))}")
        print(f"  {muted('Geschw.    ')}  {speed_col}  {dim(f'│  ⌀ {len(speed_history)} Steps: {avg_speed:.1f}s/it  │  Baseline: {BASELINE_STEP_S}s/it')}")
    else:
        print(f"  {yellow('⏳')} Log nicht gefunden — warte auf nächsten Step …")

    # ── Status Block ───────────────────────────────────────────────────────────
    print(section("STATUS", "▸", W))
    pid_str    = green(f"✓ aktiv  (PID {TRAIN_PID})") if alive else red(f"✗ beendet  (PID {TRAIN_PID})")
    print(f"  {muted('Prozess  ')}  {pid_str}")

    adapter_exists = ADAPTER_PATH.exists()
    if adapter_exists:
        size_mb = ADAPTER_PATH.stat().st_size // 1024 // 1024
        print(f"  {muted('Adapter  ')}  {green('✓ vorhanden')}  {dim(f'({size_mb} MB)')}  {magenta('◈ RUN14 FERTIG!')}")
    else:
        print(f"  {muted('Adapter  ')}  {purple('⏳ ausstehend')}  {dim('— erscheint am Ende von Run14')}")

    if log_path:
        print(f"  {muted('Log-Datei')}  {dim(log_path)}")

    # ── Alerts Block ──────────────────────────────────────────────────────────
    if alerts:
        print(section("ALERTS", "⚠", W))
        for _, msg, urgency in alerts:
            col = red if urgency == "critical" else yellow
            print(f"  {col('▶')}  {msg}")
    else:
        print()
        print(f"  {green('✓')} {dim('Keine aktiven Alerts — System läuft stabil')}")

    # ── Footer ────────────────────────────────────────────────────────────────
    print()
    discord_str = green("aktiv") if args.discord else muted("deaktiviert")
    print(dim("  " + "─"*(W-4)))
    print(f"  {muted('Discord:')} {discord_str}  {dim('│')}  {muted('Temp-Limit:')} {dim(f'{ALERT_TEMP_C}°C')}  {dim('│')}  {muted('Slow-Limit:')} {dim(f'{ALERT_STEP_SLOW_S}s/it')}  {dim('│')}  {muted('Ctrl+C: Beenden')}")
    print(dim("  " + "─"*(W-4)))

# ── Hauptschleife ─────────────────────────────────────────────────────────────
def run(args):
    global known_step

    def _exit(sig, frame):
        clear()
        print("\nDashboard beendet.")
        sys.exit(0)

    signal.signal(signal.SIGINT, _exit)
    signal.signal(signal.SIGTERM, _exit)

    print(f"Run14 Dashboard startet... (Refresh: {args.refresh}s)")
    time.sleep(1)

    while True:
        gpu      = get_gpu()
        log_path = find_latest_log()
        log_data = parse_log(log_path) if log_path else None
        alive    = pid_alive(TRAIN_PID)

        # Speed-History aktualisieren
        if log_data and log_data["step"] != known_step:
            speed_history.append(log_data["step_s"])
            known_step = log_data["step"]

        alerts = check_alerts(gpu, log_data, alive, args.discord)
        render(gpu, log_data, alive, alerts, log_path, args)

        # Bei Abschluss: Dashboard bleibt stehen, kein Loop-Exit
        if not alive and ADAPTER_PATH.exists():
            print(f"\n  {bold('Run14 ist fertig. Dashboard bleibt aktiv. Ctrl+C zum Beenden.')}")

        time.sleep(args.refresh)


# ── Entry Point ───────────────────────────────────────────────────────────────
def main():
    parser = argparse.ArgumentParser(
        description="Run14 Live-Dashboard — GPU + Fortschritt + ETA + Alerts"
    )
    parser.add_argument("--refresh",    type=int,  default=REFRESH_S,
                        help=f"Refresh-Intervall in Sekunden (default: {REFRESH_S})")
    parser.add_argument("--no-discord", dest="discord", action="store_false",
                        help="Discord-Benachrichtigungen deaktivieren")
    parser.add_argument("--temp-limit", type=int,  default=ALERT_TEMP_C,
                        dest="temp_limit",
                        help=f"GPU-Temperatur-Alert-Schwelle °C (default: {ALERT_TEMP_C})")
    parser.set_defaults(discord=True)
    args = parser.parse_args()

    global ALERT_TEMP_C
    ALERT_TEMP_C = args.temp_limit

    run(args)


if __name__ == "__main__":
    main()
