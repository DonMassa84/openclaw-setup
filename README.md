# OpenClaw Setup

**KI-Infrastruktur · Daniel Massa · Shadowmaker**  
All-in-One Installer für den OpenClaw Terminal-Workspace.

---

## Installation (eine Zeile)

```bash
curl -fsSL https://raw.githubusercontent.com/DonMassa84/openclaw-setup/main/install.sh | bash
```

Danach:

```bash
source ~/.bashrc
oc
```

---

## Was wird installiert

| Komponente | Pfad | Funktion |
|---|---|---|
| `openclaw_all_in_one.sh` | `~/openclaw_training/scripts/` | All-in-One Launcher |
| `run14_dashboard.py` | `~/openclaw_training/scripts/` | Live Terminal-Dashboard |
| `run_status_check.sh` | `~/openclaw_training/scripts/` | GPU + Training Status |
| `morgen_frueh_checklist.sh` | `~/openclaw_training/scripts/` | Post-Run14 Checklist |
| `post_run14_workflow.sh` | `~/openclaw_training/scripts/` | Migrations-Workflow |
| `run14_post_workflow.sh` | `~/openclaw_training/scripts/` | Auto-Trigger bei Fertigstellung |
| `openclaw-mission-control-dashboard.html` | `~/openclaw_training/mission_control/…` | HTML Dashboard (Purple) |
| `openclaw-run14-done.path` | `~/.config/systemd/user/` | inotify-Watcher |
| `openclaw-run14-done.service` | `~/.config/systemd/user/` | Auto-Start bei Adapter |
| `OpenClaw-Launch.desktop` | `~/Desktop/` | Desktop-Icon |
| `.bashrc` Aliase | `~/.bashrc` | Schnellbefehle |

---

## Befehle nach Installation

```bash
oc                  # tmux Workspace starten (5 Fenster, 4 Panes)
oc-status           # Tagesstatus: Run14, GPU, Disk, APIs, Timer
oc-dash             # Live Terminal-Dashboard (Purple, auto-refresh)
oc-checklist        # Post-Run14 Morgen-Checklist
oc-post             # Migrations-Workflow starten
oc-html             # Mission Control im Browser öffnen
oc-run14            # Run14 tmux-Session anhängen
oc-logs             # Run14 Log live verfolgen
oc-timers           # Alle systemd Timer anzeigen
status              # Alias für oc-status
```

---

## tmux Workspace Layout

```
Fenster 0 — workspace
  ├── Links (55%):   Live-Dashboard (run14_dashboard.py, auto-refresh 20s)
  ├── Rechts oben:   OpenCode KI-Assistent
  ├── Rechts mitte:  Run14 Progress Mirror
  └── Rechts unten:  Freie Shell

Fenster 1 — status        Tagesstatus (GPU, Disk, APIs, Timer)
Fenster 2 — mission-ctrl  Mission Control Refresh
Fenster 3 — logs          Run14 Log tail -f
Fenster 4 — linkedin      LinkedIn Post-Generator
```

---

## Auto-Trigger bei Run14-Abschluss

Der `openclaw-run14-done.path` systemd-Unit überwacht via **inotify**:

```
~/.../lora-output-qwen-v14-7b/adapter_model.safetensors
```

Sobald die Datei erscheint → Terminal öffnet sich automatisch → `run14_post_workflow.sh` läuft.

---

## Design System — Purple Edition

```
Background:  #0d0b14   Mitternachtslila
Surface:     #13101f   Karten-Hintergrund
Primary:     #a855f7   Leuchtendes Violet
Accent:      #e879f9   Magenta-Pink
Success:     #86efac   Mintgrün
Warning:     #fbbf24   Amber
Error:       #f87171   Rot
```

---

## Voraussetzungen

- Linux (Ubuntu / Linux Mint)
- `tmux`, `python3`, `git`, `curl`, `systemctl --user`
- NVIDIA GPU + `nvidia-smi` (optional, für Dashboard)
- `gnome-terminal` (für Auto-Trigger)

Der Installer prüft und installiert fehlende Pakete via `apt` automatisch.

---

## Repo-Struktur

```
openclaw-setup/
├── install.sh                              ← One-Shot Installer
├── README.md
├── scripts/
│   ├── openclaw_all_in_one.sh              ← Haupt-Launcher (--status/--dashboard/…)
│   ├── run14_dashboard.py                  ← Terminal-Dashboard
│   ├── run_status_check.sh
│   ├── morgen_frueh_checklist.sh
│   ├── post_run14_workflow.sh
│   └── run14_post_workflow.sh
├── systemd/
│   ├── openclaw-run14-done.path
│   └── openclaw-run14-done.service
└── assets/
    └── openclaw-mission-control-dashboard.html
```

---

*Shadowmaker · Daniel Massa · 2026*
