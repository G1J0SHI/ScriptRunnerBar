#!/bin/zsh
# Builds ScriptRunnerBar from source and installs the .app. Never asks anything.
#
#   ./Scripts/install.sh [options]
#
#   --scripts-dir DIR  use DIR for your scripts (created if missing, saved in settings)
#   --sign IDENTITY    sign with this code-signing identity instead of ad hoc
#   --dry-run          show the plan, change nothing
#   -h, --help         show this text
#
# Scripts folder without --scripts-dir: the one chosen in the app, else ~/Scripts.
# Run by Homebrew (it sets HOMEBREW_FORMULA_PREFIX), this installs into the formula's
# folder only: settings, running app and scripts are left alone, and nothing launches.
# The formula's bin/srb is linked onto the PATH by Homebrew, so `srb` and `srb mcp` work.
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
    print "    command line: ${CLI_LINK_DIR}/${CLI_NAME} -> inside the app"
  else
    print "    command line: ${INSTALL_DIR}/bin/${CLI_NAME} -> inside the app (Homebrew puts it on the PATH)"
  fi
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

# App Intents ("Run Script" in Shortcuts and Spotlight) needs Xcode's metadata tool, which Command Line Tools lack.
# Without it the app installs and works the same; Shortcuts can still use links (see the README).
INTENTS_TOOL="$(xcrun --find appintentsmetadataprocessor 2>/dev/null || true)"
INTENTS_WORK="$(mktemp -d)"
INTENT_FLAGS=()
if [[ -n "${INTENTS_TOOL}" ]]; then
  print '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","_IntentValueRepresentable","IntentValueQuery","Resolver"]' > "${INTENTS_WORK}/protocols.json"
  INTENT_FLAGS=(-Xswiftc -emit-const-values -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file -Xswiftc -Xfrontend -Xswiftc "${INTENTS_WORK}/protocols.json")
fi

if ! swift build "${SWIFT_FLAGS[@]}" "${INTENT_FLAGS[@]}" 2>&1 | sed 's/^/    /'; then
  die "Build failed. Please open an issue with the output above."
fi
BIN_DIR="$(swift build "${SWIFT_FLAGS[@]}" "${INTENT_FLAGS[@]}" --show-bin-path)"
BINARY="${BIN_DIR}/${APP_NAME}"
CLI_BINARY="${BIN_DIR}/${CLI_NAME}"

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
cp "${CLI_BINARY}" "${STAGED_APP}/Contents/MacOS/${CLI_NAME}"
cp "Resources/Info.plist" "${STAGED_APP}/Contents/Info.plist"
cp "Resources/AppIcon.icns" "${STAGED_APP}/Contents/Resources/AppIcon.icns"

# App Intents metadata, from the compiler's constant values. Any failure here only skips the Shortcuts action.
if [[ -n "${INTENTS_TOOL}" ]]; then
  print_step "Adding the Shortcuts action"
  find "${REPO_DIR}/Sources/${APP_NAME}" -name '*.swift' | sort > "${INTENTS_WORK}/sources.txt"
  # The build system keeps these beside the objects; the release build writes one for the whole app module.
  find "${BIN_DIR:h:h}" -path "*/Release/${APP_NAME}-p.build/*" -name '*.swiftconstvalues' > "${INTENTS_WORK}/consts.txt"
  : > "${INTENTS_WORK}/none.txt"
  if "${INTENTS_TOOL}" --output "${STAGED_APP}/Contents/Resources" --toolchain-dir "${INTENTS_TOOL:h:h:h}" \
      --module-name "${APP_NAME}" --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version 2>/dev/null | tail -1 | awk '{print $3}')" \
      --platform-family macOS --deployment-target "${OS_MAJOR}.0" --target-triple "$(uname -m)-apple-macos${OS_MAJOR}.0" \
      --source-file-list "${INTENTS_WORK}/sources.txt" --swift-const-vals-list "${INTENTS_WORK}/consts.txt" \
      --metadata-file-list "${INTENTS_WORK}/none.txt" --static-metadata-file-list "${INTENTS_WORK}/none.txt" --force >/dev/null 2>&1 \
      && [[ -f "${STAGED_APP}/Contents/Resources/Metadata.appintents/extract.actionsdata" ]]; then
    print_ok "Run Script (Shortcuts and Spotlight)"
  else
    print_warn "couldn't generate the Shortcuts action, so it is skipped. Everything else is unaffected; Shortcuts can use links."
  fi
else
  print_warn "Xcode's App Intents tool wasn't found, so there is no Shortcuts action. Links work in Shortcuts (see the README)."
fi

# Apple silicon needs a signature. Ad hoc ones change every build, so macOS can
# reset notification settings after an update; --sign avoids that.
# The command line tool is signed on its own first, then the bundle seals it.
codesign --force --sign "${SIGN_IDENTITY}" "${STAGED_APP}/Contents/MacOS/${CLI_NAME}" 2>&1 | grep -v "replacing existing signature" || true
codesign --force --sign "${SIGN_IDENTITY}" "${STAGED_APP}" 2>&1 | grep -v "replacing existing signature" || true
codesign --verify "${STAGED_APP}"

rm -rf "${APP_BUNDLE}"
mv "${STAGED_APP}" "${APP_BUNDLE}"
print_ok "${APP_BUNDLE}"

if ! $TOUCHES_USER_STATE; then
  mkdir -p "${INSTALL_DIR}/bin"
  ln -sfn "../${APP_NAME}.app/Contents/MacOS/${CLI_NAME}" "${INSTALL_DIR}/bin/${CLI_NAME}"
  print_ok "${INSTALL_DIR}/bin/${CLI_NAME} (Homebrew links it onto your PATH)"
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

# --- Command line ---
print_step "Installing the ${CLI_NAME} command"
LINK_RESULT=0
link_cli "${APP_BUNDLE}" || LINK_RESULT=$?
case "${LINK_RESULT}" in
  0) print_ok "${CLI_LINK_DIR}/${CLI_NAME}" ;;
  2) print_warn "${CLI_LINK_DIR}/${CLI_NAME} already exists and isn't ours, so it was left alone. Run it from: ${APP_BUNDLE}/Contents/MacOS/${CLI_NAME}" ;;
  *) print_warn "the ${CLI_NAME} command wasn't installed" ;;
esac
if [[ "${LINK_RESULT}" == 0 && ":${PATH}:" != *":${CLI_LINK_DIR}:"* ]]; then
  print_warn "${CLI_LINK_DIR} isn't on your PATH. Add this to ~/.zshrc:  export PATH=\"\$HOME/.local/bin:\$PATH\""
fi

# The Services menu (Finder > Services > Run a Script with ScriptRunnerBar) is cached; ask for a refresh.
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true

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
    Click the icon, or press ⌃⌥⌘R, to open the window; ⌃⌥⌘P opens Quick Run.
    Drop files or text on a script to hand them to it, or use Finder's Services menu.
    Scripts folder: ${SCRIPTS_DIR}
    Command line:   ${CLI_NAME} --help   (Tab completion: ${CLI_NAME} completions zsh)
    To uninstall:   ./Scripts/uninstall.sh

DONE
