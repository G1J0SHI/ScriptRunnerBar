# Shared by install.sh and uninstall.sh; sourced, never run.
# Exit codes: 64 bad usage, 1 cancelled or failed.

APP_NAME="ScriptRunnerBar"
BUNDLE_ID="com.ScriptRunnerBar.app"
APP_PATTERN="${APP_NAME}.app/Contents/MacOS/${APP_NAME}"
DEFAULT_APPS_DIR="${HOME}/Applications"
DEFAULT_SCRIPTS_DIR="${HOME}/Scripts"
CLI_NAME="srb"
CLI_LINK_DIR="${HOME}/.local/bin"
REPO_DIR="${${(%):-%x}:A:h:h}"

# --- Output ---

print_step() { print -P "\n%F{blue}==>%f %B$1%b"; }
print_ok()   { print -P "    %F{green}ok%f $1"; }
print_warn() { print -P "    %F{yellow}warning%f $1"; }
print_err()  { print -u2 -P "    %F{red}error%f $1"; }
die()        { print_err "$1"; exit "${2:-1}"; }

# The script's leading comment block, as --help text.
print_usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$1"
}

usage_error() {
  print -u2 "    Try --help."
  exit 64
}

# --- Paths ---

# absolute_path FLAG VALUE: expands a leading ~, requires an absolute path.
absolute_path() {
  local flag="$1" value="${2/#\~/${HOME}}"
  [[ "${value}" == /* && -n "${value%/}" ]] || die "${flag} needs an absolute path (got: $2)" 64
  print -r -- "${value%/}"
}

saved_scripts_dir() {
  defaults read "${BUNDLE_ID}" scriptsDirectory 2>/dev/null || true
}

# resolve_scripts_dir [FLAG_VALUE]: sets SCRIPTS_DIR and SCRIPTS_SOURCE
# (flag > saved in the app > default).
resolve_scripts_dir() {
  local saved
  saved="$(saved_scripts_dir)"
  if [[ -n "${1:-}" ]]; then
    SCRIPTS_DIR="$1"; SCRIPTS_SOURCE=flag
  elif [[ -n "${saved}" ]]; then
    SCRIPTS_DIR="${saved}"; SCRIPTS_SOURCE=saved
  else
    SCRIPTS_DIR="${DEFAULT_SCRIPTS_DIR}"; SCRIPTS_SOURCE=default
  fi
}

# --- The srb command ---

# our_cli_link: prints where `srb` is linked when that link is ours (a symlink into an app bundle); else nothing.
our_cli_link() {
  local link="${CLI_LINK_DIR}/${CLI_NAME}"
  [[ -L "${link}" && "$(readlink "${link}")" == */${APP_NAME}.app/Contents/MacOS/${CLI_NAME} ]] && print -r -- "${link}"
  return 0
}

# link_cli APP_BUNDLE: puts `srb` on the PATH as a symlink into the app.
# Returns 0 when linked, 1 when the bundle has no srb, 2 when something that isn't ours is already there.
link_cli() {
  local target="$1/Contents/MacOS/${CLI_NAME}" link="${CLI_LINK_DIR}/${CLI_NAME}"
  [[ -x "${target}" ]] || return 1
  mkdir -p "${CLI_LINK_DIR}"
  if [[ ( -e "${link}" || -L "${link}" ) && -z "$(our_cli_link)" ]]; then return 2; fi
  ln -sfn "${target}" "${link}"
}

# --- Running copies ---

# quit_app PATTERN: quits matches of a full binary path and waits; fails if none ran.
quit_app() {
  pgrep -f "$1" >/dev/null 2>&1 || return 1
  pkill -f "$1" || true
  local _
  for _ in {1..20}; do   # the menu bar item must go before a new copy starts
    pgrep -f "$1" >/dev/null 2>&1 || break
    sleep 0.25
  done
}

# --- Asking ---

# confirm_typed PROMPT EXPECTED: true only if EXPECTED is typed; false without a terminal.
confirm_typed() {
  [[ -t 0 ]] || return 1
  local answer
  print -n -- "$1"
  read -r answer || return 1
  [[ "${answer}" == "$2" ]]
}
