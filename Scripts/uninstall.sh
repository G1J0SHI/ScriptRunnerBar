#!/bin/zsh
# Removes ScriptRunnerBar and all it stored, so a reinstall starts from scratch:
# the app, saved settings (including your scripts-folder choice), Keychain
# request environments and caches. Asks nothing, except before touching scripts.
#
#   ./Scripts/uninstall.sh [options]
#
#   --scripts   also move your scripts folder to the Trash, after you type "yes"
#               (kept when there is no terminal to ask on)
#   --brew      also `brew uninstall` the Homebrew copy
#   --dry-run   show the plan, change nothing
#   -h, --help  show this text

set -euo pipefail
source "${0:A:h}/common.sh"

KEYCHAIN_SERVICE="${APP_NAME}"
KEYCHAIN_ACCOUNTS=(requestEnvironments)
FORMULA="scriptrunnerbar"

typeset -a o_scripts=() o_brew=() o_dry=() o_help=()
zparseopts -D -E -F -- -scripts=o_scripts -brew=o_brew -dry-run=o_dry -help=o_help h=o_help || usage_error
if (( ${#o_help} )); then print_usage "$0"; exit 0; fi
(( $# == 0 )) || { print_err "unexpected argument: $1"; usage_error; }

# --- What exists ---

APP_BUNDLES=()
for candidate in "${DEFAULT_APPS_DIR}/${APP_NAME}.app" "/Applications/${APP_NAME}.app"; do
  [[ -d "${candidate}" ]] && APP_BUNDLES+=("${candidate}")
done

# Not `path`: zsh ties it to PATH.
DATA_PATHS=()
for leftover in \
  "${HOME}/Library/Caches/${APP_NAME}" \
  "${HOME}/Library/Caches/${BUNDLE_ID}" \
  "${HOME}/Library/HTTPStorages/${BUNDLE_ID}" \
  "${HOME}/Library/Saved Application State/${BUNDLE_ID}.savedState" \
  "${HOME}/Library/Preferences/${BUNDLE_ID}.plist"
do
  [[ -e "${leftover}" ]] && DATA_PATHS+=("${leftover}")
done

HAS_SETTINGS=false
defaults read "${BUNDLE_ID}" >/dev/null 2>&1 && HAS_SETTINGS=true
FOLDER_CHOICE="$(saved_scripts_dir)"

KEYCHAIN_FOUND=()
for account in "${KEYCHAIN_ACCOUNTS[@]}"; do
  security find-generic-password -s "${KEYCHAIN_SERVICE}" -a "${account}" >/dev/null 2>&1 && KEYCHAIN_FOUND+=("${account}")
done

BREW_INSTALLED=false
if (( ${#o_brew} )) && command -v brew >/dev/null 2>&1 && brew list --formula "${FORMULA}" >/dev/null 2>&1; then
  BREW_INSTALLED=true
fi

IS_RUNNING=false
pgrep -f "${APP_PATTERN}" >/dev/null 2>&1 && IS_RUNNING=true

# --- Your scripts folder (the only thing that is asked about) ---

# Prints why a folder must not be trashed; nothing if it's fine.
scripts_dir_problem() {
  local dir="${1:A}" home="${HOME:A}" name
  [[ "${dir}" == "${home}" ]] && { print "it's your whole home folder"; return 0; }
  [[ "${dir}" == "${home}"/* ]] || { print "it isn't inside your home folder"; return 0; }
  for name in Applications Desktop Documents Downloads Library Movies Music Pictures Public; do
    [[ "${dir}" == "${home}/${name}" ]] && { print "it's your ${name} folder"; return 0; }
  done
  [[ "${REPO_DIR:A}/" == "${dir}/"* ]] && { print "it contains this ${APP_NAME} source folder"; return 0; }
  return 0
}

SCRIPTS_TO_TRASH=""     # set only when the folder exists and is safe to move
SCRIPTS_NOTE=""
if (( ${#o_scripts} )); then
  resolve_scripts_dir
  if [[ ! -d "${SCRIPTS_DIR}" ]]; then
    SCRIPTS_NOTE="your scripts folder ${SCRIPTS_DIR} doesn't exist, so there is nothing to move"
  elif [[ -n "$(scripts_dir_problem "${SCRIPTS_DIR}")" ]]; then
    SCRIPTS_NOTE="refusing to move ${SCRIPTS_DIR}: $(scripts_dir_problem "${SCRIPTS_DIR}")"
  else
    SCRIPTS_TO_TRASH="${SCRIPTS_DIR}"
  fi
fi

# --- Plan ---

print -P "\n%B${APP_NAME} uninstaller%b\n"
print "    Removing:"
$IS_RUNNING && print "      - the running app (it will be quit)"
for item in "${APP_BUNDLES[@]}"; do print "      - ${item}"; done
$HAS_SETTINGS && print "      - saved settings: favorites, history, saved requests, arguments, window position"
[[ -n "${FOLDER_CHOICE}" ]] && print "      - your scripts-folder choice (${FOLDER_CHOICE}); the folder itself stays"
for account in "${KEYCHAIN_FOUND[@]}"; do print "      - Keychain item: ${KEYCHAIN_SERVICE} / ${account} (request environments)"; done
for item in "${DATA_PATHS[@]}"; do print "      - ${item}"; done
$BREW_INSTALLED && print "      - the Homebrew formula: ${FORMULA}"
if [[ -n "${SCRIPTS_TO_TRASH}" ]]; then
  FILE_COUNT=$(find "${SCRIPTS_TO_TRASH}" -type f ! -name .DS_Store 2>/dev/null | wc -l | tr -d ' ')
  print -P "      - %F{red}your scripts folder, to the Trash:%f ${SCRIPTS_TO_TRASH} (${FILE_COUNT} files; you'll be asked first)"
fi
[[ -n "${SCRIPTS_NOTE}" ]] && print_warn "${SCRIPTS_NOTE}"

if ! { $IS_RUNNING || $HAS_SETTINGS || $BREW_INSTALLED || [[ -n "${FOLDER_CHOICE}${SCRIPTS_TO_TRASH}" ]] \
       || (( ${#APP_BUNDLES} + ${#DATA_PATHS} + ${#KEYCHAIN_FOUND} > 0 )); }; then
  print "      (nothing found: already clean)\n"
  exit 0
fi

(( ${#o_scripts} )) || print -P "\n    Your scripts are left alone. Add %B--scripts%b to be asked about moving them to the Trash."

if (( ${#o_dry} )); then
  print -P "\n    Dry run: nothing was changed.\n"
  exit 0
fi

# --- Ask before anything is removed ---

SCRIPTS_APPROVED=false
if [[ -n "${SCRIPTS_TO_TRASH}" ]]; then
  if confirm_typed $'\n    Move your scripts folder to the Trash? Type "yes" to confirm: ' yes; then
    SCRIPTS_APPROVED=true
  else
    print_warn "Keeping your scripts folder$([[ -t 0 ]] && print "." || print " (no terminal to ask on).")"
  fi
fi

print ""

# --- Remove (quit first: a running app rewrites its settings on exit) ---

if quit_app "${APP_PATTERN}"; then
  print_ok "quit the running app"
fi

if $BREW_INSTALLED; then
  brew uninstall --formula "${FORMULA}" 2>&1 | sed 's/^/    /'
  print_ok "removed the Homebrew formula"
fi

for item in "${APP_BUNDLES[@]}"; do
  if rm -rf "${item}" 2>/dev/null; then
    print_ok "removed ${item}"
  else
    print_warn "couldn't remove ${item}; run: sudo rm -rf '${item}'"
  fi
done

if $HAS_SETTINGS; then
  # The whole domain, including the scripts-folder choice.
  defaults delete "${BUNDLE_ID}" 2>/dev/null || true
  print_ok "removed saved settings${FOLDER_CHOICE:+ and your scripts-folder choice}"
fi

for account in "${KEYCHAIN_FOUND[@]}"; do
  if security delete-generic-password -s "${KEYCHAIN_SERVICE}" -a "${account}" >/dev/null 2>&1; then
    print_ok "removed Keychain item ${account}"
  else
    print_warn "couldn't remove Keychain item ${account}; delete \"${KEYCHAIN_SERVICE}\" in Keychain Access"
  fi
done

# cfprefsd caches settings and could write the old ones back out.
killall cfprefsd 2>/dev/null || true

for item in "${DATA_PATHS[@]}"; do
  if [[ -e "${item}" ]]; then
    rm -rf "${item}"
    print_ok "removed ${item:t}"
  fi
done

if $SCRIPTS_APPROVED; then
  # A plain move: Finder would trigger a macOS permission prompt.
  TRASHED="${HOME}/.Trash/${SCRIPTS_TO_TRASH:t}"
  [[ -e "${TRASHED}" ]] && TRASHED="${TRASHED} $(date '+%Y-%m-%d %H.%M.%S')"
  if mv "${SCRIPTS_TO_TRASH}" "${TRASHED}" 2>/dev/null; then
    print_ok "moved ${SCRIPTS_TO_TRASH} to the Trash"
  else
    print_warn "couldn't move ${SCRIPTS_TO_TRASH} to the Trash; your scripts are untouched"
  fi
fi

print "\n    Removed. Install again for a fresh start.\n"
print_warn "macOS keeps Launch at Login and notification permission; clear them in System Settings."
print ""
