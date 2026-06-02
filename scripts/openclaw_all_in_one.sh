#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  OPENCLAW · ALL-IN-ONE LAUNCHER                                             ║
# ║  Komplettes lokales Setup: tmux Workspace + Dashboard + Aliase              ║
# ║  Daniel Massa · Shadowmaker · KI-Infrastruktur · 2026-06-02                 ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
#
# VERWENDUNG:
#   bash ~/openclaw_training/scripts/openclaw_all_in_one.sh
#   bash ~/openclaw_training/scripts/openclaw_all_in_one.sh --status
#   bash ~/openclaw_training/scripts/openclaw_all_in_one.sh --dashboard
#   bash ~/openclaw_training/scripts/openclaw_all_in_one.sh --checklist
#   bash ~/openclaw_training/scripts/openclaw_all_in_one.sh --html
#   bash ~/openclaw_training/scripts/openclaw_all_in_one.sh --install
#
# FLAGS:
#   (kein Flag)    Startet den vollständigen tmux-Workspace
#   --status       Tagesstatus anzeigen und beenden
#   --dashboard    Nur Live-Dashboard starten
#   --checklist    Morgen-Checklist ausführen
#   --html         Mission Control im Browser öffnen
#   --install      Desktop-Icon + Alias in .bashrc einrichten
# ──────────────────────────────────────────────────────────────────────────────
set -Eeuo pipefail

# ── Pfade ─────────────────────────────────────────────────────────────────────
BASE="$HOME/openclaw_training"
SCRIPTS="$BASE/scripts"
DASHBOARD_PY="$SCRIPTS/run14_dashboard.py"
STATUS_SH="$SCRIPTS/run_status_check.sh"
CHECKLIST_SH="$SCRIPTS/morgen_frueh_checklist.sh"
POST_SH="$SCRIPTS/post_run14_workflow.sh"
POST_AUTO_SH="$SCRIPTS/run14_post_workflow.sh"
LINKEDIN_SH="$BASE/linkedin_automation/scripts/run_linkedin_generator_main.sh"
MC_HTML="$BASE/mission_control/unified_dashboard/openclaw-mission-control-dashboard.html"
MC_REFRESH="$BASE/mission_control/unified_dashboard/scripts/run_mission_control_refresh.sh"
APIS_ENV="$HOME/.config/openclaw/apis.env"
OPENCODE="$HOME/.local/bin/opencode"
PROJECT="$HOME/Projects/linuxmint-22.2-cinnamon-64bit"
ADAPTER="$BASE/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b/adapter_model.safetensors"
SELF="$(realpath "${BASH_SOURCE[0]}")"

SESSION="openclaw"

# ── ANSI Farben (Purple Design System) ───────────────────────────────────────
P='\033[0;35m'    # Purple
B='\033[1;35m'    # Bold Purple
M='\033[0;95m'    # Magenta / Accent
C='\033[0;96m'    # Cyan
G='\033[0;92m'    # Green
Y='\033[1;93m'    # Yellow
R='\033[0;91m'    # Red
W='\033[1;37m'    # White
DM='\033[2;35m'   # Dim Purple
D='\033[0m'       # Reset

# ── Hilfsfunktionen ───────────────────────────────────────────────────────────
_line()  { echo -e "${DM}  $(printf '─%.0s' $(seq 1 64))${D}"; }
_ok()    { echo -e "  ${G}✓${D}  $*"; }
_warn()  { echo -e "  ${Y}⚠${D}  $*"; }
_err()   { echo -e "  ${R}✗${D}  $*"; }
_info()  { echo -e "  ${M}▸${D}  $*"; }
_head()  { echo -e "\n${B}  ◈  $*${D}"; _line; }

# ── Splash ────────────────────────────────────────────────────────────────────
_splash() {
  clear
  echo -e "${B}"
  echo "  ╔══════════════════════════════════════════════════════════════════╗"
  echo "  ║                                                                  ║"
  echo "  ║    ██████╗  ██████╗ ███████╗███╗   ██╗ ██████╗██╗      █████╗   ║"
  echo "  ║   ██╔═══██╗██╔══██╗██╔════╝████╗  ██║██╔════╝██║     ██╔══██╗  ║"
  echo "  ║   ██║   ██║██████╔╝█████╗  ██╔██╗ ██║██║     ██║     ███████║  ║"
  echo "  ║   ██║   ██║██╔═══╝ ██╔══╝  ██║╚██╗██║██║     ██║     ██╔══██║  ║"
  echo "  ║   ╚██████╔╝██║     ███████╗██║ ╚████║╚██████╗███████╗██║  ██║  ║"
  echo "  ║    ╚═════╝ ╚═╝     ╚══════╝╚═╝  ╚═══╝ ╚═════╝╚══════╝╚═╝  ╚═╝  ║"
  echo "  ║                                                                  ║"
  echo -e "  ║${W}            KI-Infrastruktur · Daniel Massa · Shadowmaker       ${B}║"
  echo -e "  ║${P}            All-in-One Launcher · $(date '+%d.%m.%Y %H:%M')                ${B}║"
  echo "  ║                                                                  ║"
  echo "  ╚══════════════════════════════════════════════════════════════════╝"
  echo -e "${D}"
}

# ══════════════════════════════════════════════════════════════════════════════
# STATUS — Tagesstatus auf einen Blick
# ══════════════════════════════════════════════════════════════════════════════
_show_status() {
  _splash
  _head "SYSTEM STATUS · $(date '+%d.%m.%Y %H:%M:%S')"

  # Run14
  echo -e "\n  ${M}TRAINING${D}"
  if [ -f "$ADAPTER" ]; then
    _ok "Run14 ${G}FERTIG${D}  — Adapter: $(du -sh "$ADAPTER" | cut -f1)"
  elif pgrep -fa "train_lora_qwen_v14" > /dev/null 2>&1; then
    local LOG
    LOG="$(ls -1t "$BASE/logs"/run14_train_*.log 2>/dev/null | head -1 || true)"
    local PROG=""
    [ -n "$LOG" ] && PROG="$(grep -oE '[0-9]+%\|[^[]+\[[^]]+\]' "$LOG" 2>/dev/null | tail -1 | head -c 60 || true)"
    _info "Run14 läuft  ${Y}${PROG}${D}"
  else
    _warn "Run14 inaktiv  (kein Prozess, kein Adapter)"
  fi

  # GPU
  echo -e "\n  ${M}GPU${D}"
  if command -v nvidia-smi &>/dev/null; then
    local GL
    GL="$(nvidia-smi --query-gpu=temperature.gpu,utilization.gpu,memory.used,memory.total,power.draw \
      --format=csv,noheader 2>/dev/null | head -1)"
    local TEMP UTIL MU MT PWR
    TEMP="$(echo "$GL" | awk -F',' '{gsub(/ /,"",$1);print $1}')"
    UTIL="$(echo "$GL" | awk -F',' '{gsub(/ /,"",$2);print $2}')"
    MU="$(echo "$GL"   | awk -F',' '{gsub(/ /,"",$3);print $3}')"
    MT="$(echo "$GL"   | awk -F',' '{gsub(/ /,"",$4);print $4}')"
    PWR="$(echo "$GL"  | awk -F',' '{gsub(/ /,"",$5);printf "%.0f", $5}')"
    _info "Temp ${Y}${TEMP}°C${D}  Auslastung ${G}${UTIL}%${D}  VRAM ${C}${MU}/${MT} MiB${D}  Leistung ${P}${PWR}W${D}"
  else
    _warn "nvidia-smi nicht verfügbar"
  fi

  # Disk
  echo -e "\n  ${M}SPEICHER${D}"
  df -h /dev/sda2 /dev/nvme0n1p3 2>/dev/null | awk 'NR>1 {
    pct=$5+0
    col="\033[0;92m"
    if(pct>=85) col="\033[1;93m"
    if(pct>=93) col="\033[0;91m"
    printf "  %s  %-22s  %s/%s  (%s)  %s\033[0m\n", col, $1, $3, $2, $5, $6
  }'

  # APIs
  echo -e "\n  ${M}APIs${D}"
  source "$APIS_ENV" 2>/dev/null || true
  for entry in "OPENAI_API_KEY:OpenAI" "ANTHROPIC_API_KEY:Anthropic" \
               "PERPLEXITY_API_KEY:Perplexity" "DEEPSEEK_API_KEY:DeepSeek"; do
    local VAR="${entry%%:*}" LABEL="${entry##*:}"
    local VAL="${!VAR:-}"
    if [ -n "$VAL" ] && [ "${#VAL}" -gt 10 ]; then
      _ok "$LABEL  ${DM}${VAL:0:8}…${D}"
    else
      _err "$LABEL  ${R}(fehlt)${D}"
    fi
  done

  # Timer
  echo -e "\n  ${M}TIMER${D}"
  local TC
  TC="$(systemctl --user list-timers --all 2>/dev/null | grep -c '\.timer' || echo '?')"
  _info "${C}${TC}${D} aktive systemd-Timer"

  # LinkedIn
  echo -e "\n  ${M}LINKEDIN${D}"
  source "$APIS_ENV" 2>/dev/null || true
  if [ -n "${LINKEDIN_ACCESS_TOKEN:-}" ]; then
    _ok "Token aktiv  ${DM}(Ablauf 31.07.2026)${D}"
  else
    _err "Token fehlt"
  fi

  # Run14 Abschluss-Status
  echo -e "\n  ${M}POST-RUN14${D}"
  if [ -f "/tmp/run14_post_auto_done" ]; then
    _ok "Auto-Workflow bereits ausgeführt  ${DM}$(cat /tmp/run14_post_auto_done | grep DONE_AT | cut -d= -f2)${D}"
  elif systemctl --user is-active openclaw-run14-done.path &>/dev/null; then
    _info "Path-Watcher aktiv — startet automatisch bei Adapter-Fertigstellung"
  else
    _warn "Path-Watcher inaktiv"
  fi

  echo ""
  _line
  echo -e "  ${DM}Starte Workspace:${D}  ${P}bash $SELF${D}"
  echo -e "  ${DM}Live-Dashboard:  ${D}  ${P}bash $SELF --dashboard${D}"
  echo -e "  ${DM}Checklist:       ${D}  ${P}bash $SELF --checklist${D}"
  echo ""
}

# ══════════════════════════════════════════════════════════════════════════════
# DASHBOARD — Live-Terminal-Dashboard
# ══════════════════════════════════════════════════════════════════════════════
_run_dashboard() {
  if [ -f "$DASHBOARD_PY" ]; then
    python3 "$DASHBOARD_PY" "$@"
  else
    _err "run14_dashboard.py nicht gefunden: $DASHBOARD_PY"
    exit 1
  fi
}

# ══════════════════════════════════════════════════════════════════════════════
# INSTALL — Desktop-Icon + Alias einrichten
# ══════════════════════════════════════════════════════════════════════════════
_install() {
  _splash
  _head "INSTALL — Desktop-Icon + Alias"

  # Desktop-Icon
  local ICON="$HOME/Desktop/OpenClaw-Launch.desktop"
  cat > "$ICON" << DESKTOP
[Desktop Entry]
Version=1.0
Type=Application
Name=OpenClaw Launch
Comment=All-in-One KI-Workspace · Daniel Massa · Shadowmaker
Exec=bash -c "bash $SELF"
Icon=utilities-terminal
Terminal=true
Categories=Development;AI;
StartupNotify=true
DESKTOP
  chmod +x "$ICON"
  gio set "$ICON" metadata::trusted true 2>/dev/null || true
  _ok "Desktop-Icon: $ICON"

  # Alias in .bashrc (idempotent)
  if ! grep -q "openclaw_all_in_one" ~/.bashrc 2>/dev/null; then
    cat >> ~/.bashrc << ALIAS

# ── OpenClaw All-in-One ────────────────────────────────────────────────────
alias oc='bash $SELF'
alias oc-status='bash $SELF --status'
alias oc-dash='bash $SELF --dashboard'
alias oc-checklist='bash $SELF --checklist'
alias oc-html='bash $SELF --html'
# ──────────────────────────────────────────────────────────────────────────
ALIAS
    _ok "Aliase in ~/.bashrc eingetragen"
  else
    _info "Aliase bereits vorhanden — übersprungen"
  fi

  echo ""
  _info "Führe aus:  ${C}source ~/.bashrc${D}"
  _info "Dann:       ${C}oc${D}  oder Desktop-Icon doppelklicken"
  echo ""
}

# ══════════════════════════════════════════════════════════════════════════════
# WORKSPACE — tmux All-in-One Layout
# ══════════════════════════════════════════════════════════════════════════════
_start_workspace() {
  _splash
  echo -e "  ${P}▶ Starte OpenClaw Workspace …${D}\n"

  # Bestehende Session beenden
  if tmux has-session -t "$SESSION" 2>/dev/null; then
    echo -e "  ${Y}▶ Bestehende Session '$SESSION' wird neu gestartet.${D}"
    tmux kill-session -t "$SESSION"
    sleep 0.4
  fi

  # Session erstellen (Breite/Höhe dynamisch)
  local TW TH
  TW="$(tput cols 2>/dev/null || echo 200)"
  TH="$(tput lines 2>/dev/null || echo 50)"
  tmux new-session -d -s "$SESSION" -x "$TW" -y "$TH"

  # ── Fenster 0: WORKSPACE ──────────────────────────────────────────────────
  tmux rename-window -t "$SESSION:0" "workspace"

  # Layout: Links 55% | Rechts 45% (vertikal geteilt)
  tmux split-window -t "$SESSION:0"   -h -p 44
  # Rechts: 3 Zeilen
  tmux split-window -t "$SESSION:0.1" -v -p 67
  tmux split-window -t "$SESSION:0.2" -v -p 50

  # Pane 0 — Live-Dashboard
  tmux send-keys -t "$SESSION:0.0" \
    "python3 '$DASHBOARD_PY' --refresh 20 2>/dev/null \
     || { echo -e '${Y}Dashboard nicht verfügbar — Status-Check:${D}'; bash '$STATUS_SH'; exec bash; }" \
    Enter

  # Pane 1 — OpenCode
  if [ -x "$OPENCODE" ]; then
    tmux send-keys -t "$SESSION:0.1" \
      "cd '$PROJECT' && '$OPENCODE'" Enter
  else
    tmux send-keys -t "$SESSION:0.1" \
      "printf '\\033[1;35m  OpenCode bereit. Starten mit: opencode\\033[0m\\n'; cd '$PROJECT'; exec bash" Enter
  fi

  # Pane 2 — Run14 Mirror
  tmux send-keys -t "$SESSION:0.2" \
    "watch -n 10 'echo -e \"\\033[1;35m  ◈ Run14 Progress\\033[0m\"; \
     tmux capture-pane -t run14 -p 2>/dev/null | tail -6 \
     || echo \"  run14-Session nicht aktiv\"'" \
    Enter

  # Pane 3 — Shell
  tmux send-keys -t "$SESSION:0.3" \
    "printf '\\033[1;35m\\n  ╔══════════════════════════════════════╗\\n  ║  Shadowmaker Shell  · Bereit         ║\\n  ╚══════════════════════════════════════╝\\033[0m\\n'; exec bash" \
    Enter

  # ── Fenster 1: STATUS ─────────────────────────────────────────────────────
  tmux new-window -t "$SESSION" -n "status"
  tmux send-keys -t "$SESSION:1" \
    "bash '$SELF' --status; exec bash" Enter

  # ── Fenster 2: MISSION CONTROL ────────────────────────────────────────────
  tmux new-window -t "$SESSION" -n "mission-ctrl"
  tmux send-keys -t "$SESSION:2" \
    "printf '\\033[1;35m  Mission Control — manueller Refresh:\\033[0m\\n'; \
     [ -x '$MC_REFRESH' ] && bash '$MC_REFRESH' 2>/dev/null || echo '  Refresh-Script nicht gefunden'; \
     exec bash" \
    Enter

  # ── Fenster 3: LOGS ──────────────────────────────────────────────────────
  tmux new-window -t "$SESSION" -n "logs"
  tmux send-keys -t "$SESSION:3" \
    "LATEST=\$(ls -1t '$BASE/logs'/run14_train_*.log 2>/dev/null | head -1); \
     [ -n \"\$LATEST\" ] && tail -f \"\$LATEST\" || { echo 'Kein Run14-Log gefunden'; exec bash; }" \
    Enter

  # ── Fenster 4: LINKEDIN ──────────────────────────────────────────────────
  tmux new-window -t "$SESSION" -n "linkedin"
  tmux send-keys -t "$SESSION:4" \
    "printf '\\033[1;35m  LinkedIn Post-Generator:\\033[0m\\n  bash $LINKEDIN_SH\\n  bash $LINKEDIN_SH --publish\\n\\n'; exec bash" \
    Enter

  # ── tmux Theme (Purple) ───────────────────────────────────────────────────
  tmux set-option -t "$SESSION" status                     on
  tmux set-option -t "$SESSION" status-interval            5
  tmux set-option -t "$SESSION" status-style               "bg=#1a0d2e,fg=#a855f7"
  tmux set-option -t "$SESSION" status-left-length         44
  tmux set-option -t "$SESSION" status-right-length        90
  tmux set-option -t "$SESSION" status-left \
    "#[bg=#7c3aed,fg=#ffffff,bold] ◈ OPENCLAW #[bg=#1a0d2e,fg=#7c3aed,nobold]▶ #[fg=#6b5f8a]"
  tmux set-option -t "$SESSION" status-right \
    "#[fg=#6b5f8a]◂ #[fg=#a855f7]#([ -f $ADAPTER ] && echo 'Adapter ✓' || echo 'Run14 läuft') #[fg=#6b5f8a]│#[fg=#a855f7] %H:%M #[fg=#6b5f8a]│ #[bg=#7c3aed,fg=#ffffff,bold] $(whoami)@#H "
  tmux set-option -t "$SESSION" window-status-format         "#[fg=#6b5f8a] #I:#W "
  tmux set-option -t "$SESSION" window-status-current-format "#[bg=#2d2447,fg=#e879f9,bold] #I:#W ◈"
  tmux set-option -t "$SESSION" pane-border-style            "fg=#2d2447"
  tmux set-option -t "$SESSION" pane-active-border-style     "fg=#a855f7"
  tmux set-option -t "$SESSION" message-style                "bg=#7c3aed,fg=#ffffff"

  # ── Fokus auf Workspace ───────────────────────────────────────────────────
  tmux select-window -t "$SESSION:0"
  tmux select-pane   -t "$SESSION:0.0"

  echo -e "  ${G}✓ Workspace geladen — 5 Fenster · 4 Panes${D}"
  echo -e "  ${P}▶ Verbinde …${D}\n"
  sleep 0.5
  exec tmux attach-session -t "$SESSION"
}

# ══════════════════════════════════════════════════════════════════════════════
# ARGUMENT-VERARBEITUNG
# ══════════════════════════════════════════════════════════════════════════════
case "${1:-}" in
  --status)
    _show_status
    ;;
  --dashboard)
    shift
    _run_dashboard "$@"
    ;;
  --checklist)
    bash "$CHECKLIST_SH"
    ;;
  --post)
    bash "$POST_SH"
    ;;
  --html)
    xdg-open "$MC_HTML" 2>/dev/null \
      || echo -e "  ${Y}Öffne manuell:${D} $MC_HTML"
    ;;
  --install)
    _install
    ;;
  --help|-h)
    echo -e "\n${B}  OpenClaw All-in-One Launcher${D}\n"
    echo -e "  ${P}bash $SELF${D}              Workspace starten (Standard)"
    echo -e "  ${P}bash $SELF --status${D}     Tagesstatus anzeigen"
    echo -e "  ${P}bash $SELF --dashboard${D}  Live-Terminal-Dashboard"
    echo -e "  ${P}bash $SELF --checklist${D}  Post-Run14 Morgen-Checklist"
    echo -e "  ${P}bash $SELF --post${D}       post_run14_workflow.sh"
    echo -e "  ${P}bash $SELF --html${D}       Mission Control im Browser"
    echo -e "  ${P}bash $SELF --install${D}    Desktop-Icon + .bashrc Aliase"
    echo ""
    ;;
  "")
    _start_workspace
    ;;
  *)
    echo -e "  ${R}Unbekanntes Argument: $1${D}  →  --help für Hilfe"
    exit 1
    ;;
esac
