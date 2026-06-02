#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  OPENCLAW · ONE-SHOT INSTALLER                                              ║
# ║  curl -fsSL https://raw.githubusercontent.com/DonMassa84/openclaw-setup/   ║
# ║       main/install.sh | bash                                                ║
# ║                                                                             ║
# ║  Installiert:                                                               ║
# ║  · openclaw_all_in_one.sh      All-in-One Launcher + tmux Workspace        ║
# ║  · run14_dashboard.py          Live Terminal-Dashboard (Purple)             ║
# ║  · run_status_check.sh         GPU + Training Kurzstatus                   ║
# ║  · morgen_frueh_checklist.sh   Post-Run14 Morgen-Checklist                 ║
# ║  · post_run14_workflow.sh      Migrations-Workflow                         ║
# ║  · run14_post_workflow.sh      Automatischer Post-Trigger                  ║
# ║  · openclaw-run14-done.path    systemd Path-Unit (inotify)                 ║
# ║  · openclaw-run14-done.service systemd Service-Unit                        ║
# ║  · Desktop-Icon                OpenClaw Launch                             ║
# ║  · ~/.bashrc Aliase            oc, status, oc-dash, oc-status …            ║
# ║  · Mission Control Dashboard   HTML (Purple Design)                        ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -Eeuo pipefail

# ── Farben ────────────────────────────────────────────────────────────────────
B='\033[1;35m'; M='\033[0;95m'; G='\033[0;92m'
Y='\033[1;93m'; R='\033[0;91m'; D='\033[0m'; C='\033[0;96m'

_ok()   { echo -e "  ${G}✓${D}  $*"; }
_info() { echo -e "  ${M}▸${D}  $*"; }
_warn() { echo -e "  ${Y}⚠${D}  $*"; }
_err()  { echo -e "  ${R}✗${D}  $*" >&2; }
_head() { echo -e "\n${B}  ◈  $*${D}\n  $(printf '─%.0s' $(seq 1 56))"; }

REPO_RAW="https://raw.githubusercontent.com/DonMassa84/openclaw-setup/main"
BASE="$HOME/openclaw_training"
SCRIPTS="$BASE/scripts"
MC_DIR="$BASE/mission_control/unified_dashboard"
SYSTEMD_DIR="$HOME/.config/systemd/user"
DESKTOP_DIR="$HOME/Desktop"

# ── Splash ────────────────────────────────────────────────────────────────────
clear
echo -e "${B}"
echo "  ╔══════════════════════════════════════════════════════════════════╗"
echo "  ║   ◈  OPENCLAW · INSTALLER · Daniel Massa · Shadowmaker          ║"
echo "  ║      KI-Infrastruktur · All-in-One Setup · $(date '+%d.%m.%Y')         ║"
echo "  ╚══════════════════════════════════════════════════════════════════╝"
echo -e "${D}"

# ── Voraussetzungen prüfen ────────────────────────────────────────────────────
_head "VORAUSSETZUNGEN"

MISSING=0
for cmd in tmux python3 git curl systemctl notify-send; do
  if command -v "$cmd" &>/dev/null; then
    _ok "$cmd"
  else
    _warn "$cmd fehlt — wird ggf. installiert"
    MISSING=1
  fi
done

if [ "$MISSING" -eq 1 ]; then
  _info "Installiere fehlende Pakete …"
  sudo apt-get install -y tmux python3 git curl libnotify-bin 2>/dev/null \
    && _ok "Pakete installiert" \
    || _warn "apt fehlgeschlagen — manuelle Installation nötig"
fi

# ── Verzeichnisse ─────────────────────────────────────────────────────────────
_head "VERZEICHNISSE"
for d in \
  "$SCRIPTS/maintenance" \
  "$BASE/logs" \
  "$BASE/reports" \
  "$BASE/modules/usb-llm-data-pipeline/lora-output-qwen-v14-7b" \
  "$MC_DIR/data" \
  "$MC_DIR/scripts" \
  "$SYSTEMD_DIR" \
  "$DESKTOP_DIR"; do
  mkdir -p "$d"
  _ok "$d"
done

# ── Datei-Download-Funktion ───────────────────────────────────────────────────
_fetch() {
  local src="$1" dst="$2" exe="${3:-0}"
  if curl -fsSL "${REPO_RAW}/${src}" -o "$dst" 2>/dev/null; then
    [ "$exe" = "1" ] && chmod +x "$dst"
    _ok "${dst##$HOME/}"
  else
    _err "Download fehlgeschlagen: $src"
  fi
}

# ── Scripts ───────────────────────────────────────────────────────────────────
_head "SCRIPTS INSTALLIEREN"
_fetch "scripts/openclaw_all_in_one.sh"                     "$SCRIPTS/openclaw_all_in_one.sh"                     1
_fetch "scripts/openclaw_start.sh"                          "$SCRIPTS/openclaw_start.sh"                          1
_fetch "scripts/run14_dashboard.py"                         "$SCRIPTS/run14_dashboard.py"                         0
_fetch "scripts/run_status_check.sh"                        "$SCRIPTS/run_status_check.sh"                        1
_fetch "scripts/morgen_frueh_checklist.sh"                  "$SCRIPTS/morgen_frueh_checklist.sh"                  1
_fetch "scripts/post_run14_workflow.sh"                     "$SCRIPTS/post_run14_workflow.sh"                     1
_fetch "scripts/run14_post_workflow.sh"                     "$SCRIPTS/run14_post_workflow.sh"                     1
_fetch "scripts/maintenance/run14_completion_hook.sh"       "$SCRIPTS/maintenance/run14_completion_hook.sh"       1
_fetch "scripts/maintenance/run14_auto_monitor.sh"          "$SCRIPTS/maintenance/run14_auto_monitor.sh"          1

# ── Mission Control HTML ──────────────────────────────────────────────────────
_head "MISSION CONTROL DASHBOARD"
_fetch "assets/openclaw-mission-control-dashboard.html" \
       "$MC_DIR/openclaw-mission-control-dashboard.html" 0

# ── systemd Units ─────────────────────────────────────────────────────────────
_head "SYSTEMD UNITS"
_fetch "systemd/openclaw-run14-done.path"    "$SYSTEMD_DIR/openclaw-run14-done.path"    0
_fetch "systemd/openclaw-run14-done.service" "$SYSTEMD_DIR/openclaw-run14-done.service" 0

systemctl --user daemon-reload 2>/dev/null && _ok "daemon-reload"
systemctl --user enable --now openclaw-run14-done.path 2>/dev/null \
  && _ok "openclaw-run14-done.path aktiviert" \
  || _warn "Path-Unit konnte nicht aktiviert werden (DISPLAY nötig?)"

# ── Desktop-Icon ──────────────────────────────────────────────────────────────
_head "DESKTOP-ICON"
cat > "$DESKTOP_DIR/OpenClaw-Launch.desktop" << DESKTOP
[Desktop Entry]
Version=1.0
Type=Application
Name=OpenClaw Launch
Comment=All-in-One KI-Workspace · Daniel Massa · Shadowmaker
Exec=bash -c "bash $SCRIPTS/openclaw_all_in_one.sh"
Icon=utilities-terminal
Terminal=true
Categories=Development;AI;
StartupNotify=true
DESKTOP
chmod +x "$DESKTOP_DIR/OpenClaw-Launch.desktop"
gio set "$DESKTOP_DIR/OpenClaw-Launch.desktop" metadata::trusted true 2>/dev/null || true
_ok "Desktop-Icon: $DESKTOP_DIR/OpenClaw-Launch.desktop"

# ── .bashrc Aliase ────────────────────────────────────────────────────────────
_head ".BASHRC ALIASE"
MARKER="# ── openclaw-setup installer"
if grep -q "$MARKER" ~/.bashrc 2>/dev/null; then
  _info "Aliase bereits vorhanden — übersprungen"
else
  cat >> ~/.bashrc << BASHRC

$MARKER ────────────────────────────────────
alias oc='bash $SCRIPTS/openclaw_all_in_one.sh'
alias oc-status='bash $SCRIPTS/openclaw_all_in_one.sh --status'
alias oc-dash='bash $SCRIPTS/openclaw_all_in_one.sh --dashboard'
alias oc-checklist='bash $SCRIPTS/openclaw_all_in_one.sh --checklist'
alias oc-post='bash $SCRIPTS/openclaw_all_in_one.sh --post'
alias oc-html='bash $SCRIPTS/openclaw_all_in_one.sh --html'
alias oc-run14='tmux attach-session -t run14 2>/dev/null || echo "run14 nicht aktiv"'
alias oc-logs='tail -f \$(ls -1t $BASE/logs/run14_train_*.log 2>/dev/null | head -1) 2>/dev/null || echo "kein Log"'
alias oc-timers='systemctl --user list-timers --all'
# ── status Funktion ─────────────────────────────────────────────────────────
status() { bash $SCRIPTS/openclaw_all_in_one.sh --status; }
# ── Purple Prompt ──────────────────────────────────────────────────────────
__oc_git_branch() { git -C "\$(pwd)" rev-parse --abbrev-ref HEAD 2>/dev/null | sed 's/.*/ (git:&)/'; }
export PS1="\[\033[1;35m\]◈ shadowmaker\[\033[0;35m\]@\h \[\033[0;96m\]\W\[\033[0;95m\]\$(__oc_git_branch)\[\033[0;35m\] ▸\[\033[0m\] "
# ───────────────────────────────────────────────────────────────────────────
BASHRC
  _ok "Aliase in ~/.bashrc eingetragen"
fi

# ── Abschluss ─────────────────────────────────────────────────────────────────
echo -e "\n${B}  ╔══════════════════════════════════════════════════════════════════╗"
echo    "  ║  ✓  OPENCLAW SETUP ABGESCHLOSSEN                               ║"
echo    "  ╚══════════════════════════════════════════════════════════════════╝"
echo -e "${D}"
echo -e "  ${M}Nächste Schritte:${D}"
echo -e "  ${C}1.${D}  source ~/.bashrc"
echo -e "  ${C}2.${D}  oc                    (Workspace starten)"
echo -e "  ${C}3.${D}  oc-status             (Tagesstatus)"
echo -e "  ${C}4.${D}  Desktop-Icon doppelklicken"
echo ""
