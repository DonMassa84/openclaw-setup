#!/usr/bin/env bash
# ╔═══════════════════════════════════════════════════════════════════════════╗
# ║           OPENCLAW — ALL-IN-ONE TERMINAL LAUNCHER                        ║
# ║           Daniel Massa · Shadowmaker · KI-Infrastruktur                  ║
# ╚═══════════════════════════════════════════════════════════════════════════╝
# Startet ein vollständiges tmux-Workspace-Layout mit:
#   Pane 0 (links groß)  : Live-Dashboard (run14_dashboard.py)
#   Pane 1 (rechts oben) : OpenCode KI-Assistent
#   Pane 2 (rechts mitte): tmux run14 mirror (Training-Progress)
#   Pane 3 (rechts unten): Shell (freie Eingabe)
#   Fenster 2            : run_status_check.sh (on-demand)
#   Fenster 3            : Mission Control Daten-Refresh
#
# Aufruf:  bash ~/openclaw_training/scripts/openclaw_start.sh
#          bash ~/openclaw_training/scripts/openclaw_start.sh --no-opencode
# ─────────────────────────────────────────────────────────────────────────────
set -Eeuo pipefail

SESSION="openclaw"
SCRIPT_DIR="$HOME/openclaw_training/scripts"
DASHBOARD_PY="$SCRIPT_DIR/run14_dashboard.py"
STATUS_SH="$SCRIPT_DIR/run_status_check.sh"
REFRESH_SH="$HOME/openclaw_training/mission_control/unified_dashboard/scripts/run_mission_control_refresh.sh"
OPENCODE_BIN="$HOME/.local/bin/opencode"
PROJECT_DIR="$HOME/Projects/linuxmint-22.2-cinnamon-64bit"

# ── Farben für Splash ─────────────────────────────────────────────────────────
P='\033[0;35m'   # Purple
B='\033[1;35m'   # Bold Purple
C='\033[0;36m'   # Cyan
G='\033[0;32m'   # Green
Y='\033[1;33m'   # Yellow
R='\033[0;31m'   # Red
W='\033[1;37m'   # White
D='\033[0m'      # Reset

# ── Splash Screen ─────────────────────────────────────────────────────────────
clear
echo -e "${B}"
echo "  ╔══════════════════════════════════════════════════════════════════╗"
echo "  ║                                                                  ║"
echo "  ║    ██████╗ ██████╗ ███████╗███╗   ██╗ ██████╗██╗      █████╗    ║"
echo "  ║   ██╔═══██╗██╔══██╗██╔════╝████╗  ██║██╔════╝██║     ██╔══██╗   ║"
echo "  ║   ██║   ██║██████╔╝█████╗  ██╔██╗ ██║██║     ██║     ███████║   ║"
echo "  ║   ██║   ██║██╔═══╝ ██╔══╝  ██║╚██╗██║██║     ██║     ██╔══██║   ║"
echo "  ║   ╚██████╔╝██║     ███████╗██║ ╚████║╚██████╗███████╗██║  ██║   ║"
echo "  ║    ╚═════╝ ╚═╝     ╚══════╝╚═╝  ╚═══╝ ╚═════╝╚══════╝╚═╝  ╚═╝   ║"
echo "  ║                                                                  ║"
echo -e "  ║${W}              KI-Infrastruktur · Daniel Massa                    ${B}║"
echo -e "  ║${P}              Shadowmaker System · All-in-One Launch              ${B}║"
echo "  ║                                                                  ║"
echo "  ╚══════════════════════════════════════════════════════════════════╝"
echo -e "${D}"

sleep 1

# ── Argumente ─────────────────────────────────────────────────────────────────
NO_OPENCODE=0
for arg in "$@"; do
  [[ "$arg" == "--no-opencode" ]] && NO_OPENCODE=1
done

# ── Bestehende Session aufräumen ──────────────────────────────────────────────
if tmux has-session -t "$SESSION" 2>/dev/null; then
  echo -e "${Y}  ▶ Session '${SESSION}' existiert bereits — wird neu geladen.${D}"
  tmux kill-session -t "$SESSION"
  sleep 0.5
fi

# ── Haupt-Session erstellen ───────────────────────────────────────────────────
echo -e "${P}  ▶ Erstelle tmux-Session '${SESSION}'...${D}"
tmux new-session -d -s "$SESSION" -x 220 -y 50

# ── Fenster 1: WORKSPACE (Split-Layout) ──────────────────────────────────────
tmux rename-window -t "$SESSION:0" "workspace"

# Vertikal teilen: links 55% / rechts 45%
tmux split-window -t "$SESSION:0" -h -p 45

# Rechte Seite: 3x horizontal teilen
tmux split-window -t "$SESSION:0.1" -v -p 66
tmux split-window -t "$SESSION:0.2" -v -p 50

# ── Pane 0 (links): Live-Dashboard ───────────────────────────────────────────
tmux send-keys -t "$SESSION:0.0" \
  "cd '$SCRIPT_DIR' && python3 '$DASHBOARD_PY' --refresh 20 2>/dev/null || bash '$STATUS_SH'; exec bash" Enter

# ── Pane 1 (rechts oben): OpenCode ───────────────────────────────────────────
if [[ "$NO_OPENCODE" -eq 0 ]] && [[ -x "$OPENCODE_BIN" ]]; then
  tmux send-keys -t "$SESSION:0.1" \
    "cd '$PROJECT_DIR' && '$OPENCODE_BIN'" Enter
else
  tmux send-keys -t "$SESSION:0.1" \
    "echo -e '\\033[1;35m  OpenCode bereit. Starten mit: opencode\\033[0m'; cd '$PROJECT_DIR'; exec bash" Enter
fi

# ── Pane 2 (rechts mitte): Run14 Training-Mirror ────────────────────────────
tmux send-keys -t "$SESSION:0.2" \
  "watch -n 10 'tmux capture-pane -t run14 -p 2>/dev/null | tail -8 || echo \"run14 nicht aktiv\"'" Enter

# ── Pane 3 (rechts unten): Shell ─────────────────────────────────────────────
tmux send-keys -t "$SESSION:0.3" \
  "cd '$HOME' && echo -e '\\033[1;35m  ╔══════════════════════════════════════╗\\n  ║  Shadowmaker Shell · Bereit          ║\\n  ╚══════════════════════════════════════╝\\033[0m'" Enter

# ── Fenster 2: STATUS CHECK ───────────────────────────────────────────────────
tmux new-window -t "$SESSION" -n "status"
tmux send-keys -t "$SESSION:1" \
  "echo -e '\\033[1;35m  Drücke Enter für vollständigen Status-Check...\\033[0m'; read -r; bash '$STATUS_SH'; exec bash" Enter

# ── Fenster 3: MISSION CONTROL ───────────────────────────────────────────────
tmux new-window -t "$SESSION" -n "mission-ctrl"
tmux send-keys -t "$SESSION:2" \
  "echo -e '\\033[1;35m  Mission Control Refresh läuft alle 30 Min via systemd.\\n  Manuell: Enter drücken\\033[0m'; read -r; bash '$REFRESH_SH' 2>/dev/null || echo 'Refresh-Script nicht gefunden'; exec bash" Enter

# ── Fenster 4: LOGS ───────────────────────────────────────────────────────────
tmux new-window -t "$SESSION" -n "logs"
tmux send-keys -t "$SESSION:3" \
  "tail -f \$(ls -1t '$HOME/openclaw_training/logs'/run14_train_*.log 2>/dev/null | head -1) 2>/dev/null || echo 'Kein Run14-Log gefunden'; exec bash" Enter

# ── Zurück zu Workspace ───────────────────────────────────────────────────────
tmux select-window -t "$SESSION:0"
tmux select-pane -t "$SESSION:0.0"

# ── tmux Theme (Purple) ───────────────────────────────────────────────────────
tmux set-option -t "$SESSION" status on
tmux set-option -t "$SESSION" status-style "bg=#1a0d2e,fg=#a855f7"
tmux set-option -t "$SESSION" status-left-length 40
tmux set-option -t "$SESSION" status-right-length 80
tmux set-option -t "$SESSION" status-left \
  "#[bg=#7c3aed,fg=#ffffff,bold] ◈ OPENCLAW #[bg=#1a0d2e,fg=#7c3aed]▶ #[fg=#6b5f8a]"
tmux set-option -t "$SESSION" status-right \
  "#[fg=#6b5f8a]◂ #[fg=#a855f7]Run14: #[fg=#e879f9]#{?#{==:#{session_name},openclaw},AKTIV,—} #[fg=#6b5f8a]│ #[fg=#a855f7]%H:%M #[fg=#6b5f8a]│ #[bg=#7c3aed,fg=#ffffff] #(whoami)@#H "
tmux set-option -t "$SESSION" window-status-format \
  "#[fg=#6b5f8a] #I:#W "
tmux set-option -t "$SESSION" window-status-current-format \
  "#[bg=#2d2447,fg=#e879f9,bold] #I:#W ◈"
tmux set-option -t "$SESSION" pane-border-style "fg=#2d2447"
tmux set-option -t "$SESSION" pane-active-border-style "fg=#a855f7"
tmux set-option -t "$SESSION" message-style "bg=#7c3aed,fg=#ffffff"

# ── Anhängen ──────────────────────────────────────────────────────────────────
echo -e "${G}  ✓ Workspace geladen — ${W}4 Fenster${G}, ${W}4 Panes${G} aktiv${D}"
echo -e "${P}  ▶ Verbinde mit Session '${SESSION}'...${D}"
echo ""
exec tmux attach-session -t "$SESSION"
