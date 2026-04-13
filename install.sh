#!/usr/bin/env bash
# =============================================================================
# RepoGuard installer
# -----------------------------------------------------------------------------
# Downloads the main `repoguard` script into ~/.local/bin, makes it executable,
# and ensures ~/.local/bin is on PATH in the user's shell rc file.
#
# Audit before running:
#   curl -fsSL https://raw.githubusercontent.com/entropyvortex/repoguard/HEAD/install.sh -o install.sh
#   less install.sh
#   bash install.sh
#
# Environment overrides:
#   REPOGUARD_REPO     owner/name slug (default: entropyvortex/repoguard)
#   REPOGUARD_REF      git ref to install from (default: HEAD -- default branch)
#   REPOGUARD_PREFIX   install directory (default: $HOME/.local/bin)
# =============================================================================

set -euo pipefail

REPO="${REPOGUARD_REPO:-entropyvortex/repoguard}"
REF="${REPOGUARD_REF:-HEAD}"
INSTALL_DIR="${REPOGUARD_PREFIX:-$HOME/.local/bin}"
CONFIG_DIR="$HOME/.config/repoguard"
SCRIPT_NAME="repoguard"
SOURCE_URL="https://raw.githubusercontent.com/${REPO}/${REF}/repoguard"

err() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

command -v curl >/dev/null 2>&1 || err "curl is required"
command -v jq   >/dev/null 2>&1 || err "jq is required (repoguard depends on it)"

printf 'Installing RepoGuard from %s\n' "$SOURCE_URL"

mkdir -p "$INSTALL_DIR" "$CONFIG_DIR"
chmod 700 "$CONFIG_DIR"

# Download to a temp file first, then move into place atomically so a failed
# download never leaves a broken binary on disk.
tmp=$(mktemp "${TMPDIR:-/tmp}/repoguard.XXXXXX")
trap 'rm -f "$tmp"' EXIT

if ! curl -fsSL --max-time 30 "$SOURCE_URL" -o "$tmp"; then
  err "Failed to download $SOURCE_URL"
fi

# Sanity check: must be an executable bash script starting with a shebang and
# containing a known marker. Protects against a 200 OK serving HTML.
if ! head -n1 "$tmp" | grep -q '^#!.*bash'; then
  err "Downloaded file is not a bash script"
fi
if ! grep -q 'RepoGuard' "$tmp"; then
  err "Downloaded file does not look like repoguard"
fi

install -m 0755 "$tmp" "${INSTALL_DIR}/${SCRIPT_NAME}"

# Report the real version the user just installed (single source of truth:
# the VERSION= line inside the script itself).
installed_version=$(awk -F'"' '/^readonly VERSION=/ {print $2; exit}' "${INSTALL_DIR}/${SCRIPT_NAME}")
printf 'Installed repoguard %s to %s\n' "${installed_version:-unknown}" "${INSTALL_DIR}/${SCRIPT_NAME}"

# Paired sentinel markers written around the PATH block we append. These
# MUST stay in sync with the PATH_MARKER_BEGIN / PATH_MARKER_END constants
# in `repoguard` so that `repoguard disable-git-wrapper` can remove the
# installer-added block through the same awk filter.
PATH_MARKER_BEGIN="# >>> repoguard git-wrapper PATH >>>"
PATH_MARKER_END="# <<< repoguard git-wrapper PATH <<<"

# Add ~/.local/bin to PATH in the active shell rc file if it isn't there.
# Skip if any `.local/bin` reference already exists so we never duplicate
# an existing configuration the user (or another tool) already set up.
add_path_line() {
  local rcfile="$1"
  [[ -z "$rcfile" ]] && return 0
  if [[ -f "$rcfile" ]] && grep -Fq '.local/bin' "$rcfile"; then
    return 0
  fi
  {
    printf '\n%s\n' "$PATH_MARKER_BEGIN"
    printf '# Added by: repoguard install.sh\n'
    printf '# Remove with: repoguard disable-git-wrapper\n'
    # shellcheck disable=SC2016 # literal rcfile line, $HOME must stay unexpanded
    printf 'export PATH="$HOME/.local/bin:$PATH"\n'
    printf '%s\n' "$PATH_MARKER_END"
  } >> "$rcfile"
  printf 'Added ~/.local/bin to PATH in %s\n' "$rcfile"
}

case "${SHELL:-}" in
  */zsh)  add_path_line "$HOME/.zshrc"  ;;
  */fish) printf 'Detected fish. Add this to ~/.config/fish/config.fish manually:\n'
          # shellcheck disable=SC2016 # literal fish syntax shown to the user
          printf '  set -gx PATH $HOME/.local/bin $PATH\n' ;;
  *)      add_path_line "$HOME/.bashrc" ;;
esac

printf '\nNext steps:\n'
# shellcheck disable=SC2016 # literal shell syntax shown to the user
printf '  1. Open a new shell (or run: exec $SHELL)\n'
printf '  2. repoguard setup\n'
printf '  3. repoguard enable-git-wrapper   (optional, see README)\n'
