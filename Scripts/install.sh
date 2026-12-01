#!/bin/zsh
# Builds ScriptRunnerBar from source and installs the .app. Never asks anything.
#
#   ./Scripts/install.sh [options]
#
#   --scripts-dir DIR  use DIR for your scripts (created if missing, saved in settings)
#   --sign IDENTITY    sign with this keychain certificate instead of ad hoc
#   --dry-run          show the plan, change nothing
#   -h, --help         show this text
#
# Scripts folder without --scripts-dir: the one chosen in the app, else ~/Scripts.
# Run by Homebrew (it sets HOMEBREW_FORMULA_PREFIX), this installs into the formula's
# folder only: settings, running app and scripts are left alone, and nothing launches.
# SWIFT_BUILD_FLAGS adds `swift build` flags (the formula passes --disable-sandbox).

set -euo pipefail
source "${0:A:h}/common.sh"

typeset -a o_scripts=() o_sign=() o_dry=() o_help=()
zparseopts -D -E -F -- -scripts-dir:=o_scripts -sign:=o_sign -dry-run=o_dry -help=o_help h=o_help || usage_error
if (( ${#o_help} )); then print_usage "$0"; exit 0; fi
(( $# == 0 )) || { print_err "unexpected argument: $1"; usage_error; }

# --- Options ---

INSTALL_DIR="${DEFAULT_APPS_DIR}"
TOUCHES_USER_STATE=true     # quit, settings, launch; all off under Homebrew
if [[ -n "${HOMEBREW_FORMULA_PREFIX:-}" ]]; then
  INSTALL_DIR="${HOMEBREW_FORMULA_PREFIX}"
  TOUCHES_USER_STATE=false
  (( ${#o_scripts} == 0 )) || die "--scripts-dir changes your settings, which a Homebrew install never touches" 64
fi
SIGN_IDENTITY="-"           # ad hoc
(( ${#o_sign} == 0 )) || SIGN_IDENTITY="${o_sign[-1]#=}"

SCRIPTS_FLAG=""
(( ${#o_scripts} == 0 )) || SCRIPTS_FLAG="$(absolute_path --scripts-dir "${o_scripts[-1]#=}")"
if $TOUCHES_USER_STATE; then resolve_scripts_dir "${SCRIPTS_FLAG}"; fi

APP_BUNDLE="${INSTALL_DIR}/${APP_NAME}.app"
BINARY_PATH="${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
# ${=VAR} word-splits on purpose.
SWIFT_FLAGS=(-c release ${=SWIFT_BUILD_FLAGS:-})

print -P "\n%B${APP_NAME} installer%b"

if (( ${#o_dry} )); then
  print_step "Dry run: nothing will be changed"
  print "    install to:   ${APP_BUNDLE}"
  print "    signing:      $([[ "${SIGN_IDENTITY}" == - ]] && print "ad hoc" || print "${SIGN_IDENTITY}")"
  if $TOUCHES_USER_STATE; then
    print "    scripts:      ${SCRIPTS_DIR} (${SCRIPTS_SOURCE}$([[ -d "${SCRIPTS_DIR}" ]] || print ", doesn't exist yet"))"
    print "    running app:  quit first if running, launch the new one afterwards"
  fi
  print ""
  exit 0
fi

cd "${REPO_DIR}"

# --- Preflight ---
print_step "Checking requirements"

OS_MAJOR=$(sw_vers -productVersion | cut -d. -f1)
if (( OS_MAJOR < 26 )); then
  die "macOS 26 or later required (found $(sw_vers -productVersion))"
fi
print_ok "macOS $(sw_vers -productVersion)"

if ! command -v swift >/dev/null 2>&1; then
  print_err "No Swift toolchain found. Install it, then re-run this script:"
  print "\n      xcode-select --install\n"
  exit 1
fi

SWIFT_VERSION="$(swift --version 2>&1 | grep -o 'Swift version [0-9.]*' | head -1)"
SWIFT_NUMBER="${SWIFT_VERSION##* }"
SWIFT_MAJOR="${SWIFT_NUMBER%%.*}"
SWIFT_MINOR=0
[[ "$SWIFT_NUMBER" == *.* ]] && SWIFT_MINOR="${${SWIFT_NUMBER#*.}%%.*}"
if (( ${SWIFT_MAJOR:-0} < 6 || (${SWIFT_MAJOR:-0} == 6 && ${SWIFT_MINOR:-0} < 2) )); then
  print_err "Swift 6.2 or later required (found ${SWIFT_VERSION:-none})"
  print "\n      Update Xcode or the Command Line Tools, then re-run this script.\n"
  exit 1
fi
print_ok "${SWIFT_VERSION}"

# --- Build ---
print_step "Building"

if ! swift build "${SWIFT_FLAGS[@]}" 2>&1 | sed 's/^/    /'; then
  die "Build failed. Please open an issue with the output above."
fi
BINARY="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)/${APP_NAME}"

# --- Quit the running copy ---
if $TOUCHES_USER_STATE && quit_app "${BINARY_PATH}"; then
  print_ok "quit the running copy"
fi

# --- Assemble the .app ---
# Staged beside the destination, then moved in: a failure never leaves a broken app.
print_step "Installing to ${INSTALL_DIR}"

mkdir -p "${INSTALL_DIR}"
STAGE="$(mktemp -d "${INSTALL_DIR}/.${APP_NAME}.XXXXXX")"
trap 'rm -rf "${STAGE}"' EXIT
STAGED_APP="${STAGE}/${APP_NAME}.app"

mkdir -p "${STAGED_APP}/Contents/MacOS" "${STAGED_APP}/Contents/Resources"
cp "${BINARY}" "${STAGED_APP}/Contents/MacOS/${APP_NAME}"
cp "Resources/Info.plist" "${STAGED_APP}/Contents/Info.plist"
cp "Resources/AppIcon.icns" "${STAGED_APP}/Contents/Resources/AppIcon.icns"

# Apple silicon needs a signature. Ad hoc ones change every build, so macOS re-asks
# for Keychain and notification access after an update; --sign avoids that.
codesign --force --sign "${SIGN_IDENTITY}" "${STAGED_APP}" 2>&1 | grep -v "replacing existing signature" || true
codesign --verify "${STAGED_APP}"

rm -rf "${APP_BUNDLE}"
mv "${STAGED_APP}" "${APP_BUNDLE}"
print_ok "${APP_BUNDLE}"

if ! $TOUCHES_USER_STATE; then
  exit 0
fi

# --- Scripts folder ---
case "${SCRIPTS_SOURCE}" in
  flag)  defaults write "${BUNDLE_ID}" scriptsDirectory -string "${SCRIPTS_DIR}"
         print_ok "saved ${SCRIPTS_DIR} as your scripts folder" ;;
  saved) # Never recreate a chosen folder: its drive may just be unplugged.
         [[ -d "${SCRIPTS_DIR}" ]] || print_warn "Your scripts folder doesn't exist right now: ${SCRIPTS_DIR}" ;;
esac

if [[ "${SCRIPTS_SOURCE}" != saved && ! -d "${SCRIPTS_DIR}" ]]; then
  mkdir -p "${SCRIPTS_DIR}"

  cat > "${SCRIPTS_DIR}/hello.sh" <<'SCRIPT'
#!/bin/zsh
# @name: Hello
# @description: Example script

echo "ScriptRunnerBar is working."
SCRIPT

  chmod 755 "${SCRIPTS_DIR}/hello.sh"
  print_ok "created ${SCRIPTS_DIR} with an example script"
fi

# --- Launch ---
open "${APP_BUNDLE}"

# A second copy would add a second menu bar icon and fight over the hotkey.
sleep 1
OTHER_COPIES=("${(@f)$(pgrep -fl "${APP_PATTERN}" | grep -v -F "${BINARY_PATH}" || true)}")
if [[ -n "${OTHER_COPIES[*]}" ]]; then
  print_warn "Another copy of ${APP_NAME} is also running; quit it to avoid two menu bar icons:"
  printf '      %s\n' "${OTHER_COPIES[@]}"
fi

cat <<DONE

    Done. ${APP_NAME} is running in the menu bar (terminal icon).
    Click the icon, or press ⌃⌥⌘R, to open the window.
    Scripts folder: ${SCRIPTS_DIR}
    To uninstall:   ./Scripts/uninstall.sh

DONE
