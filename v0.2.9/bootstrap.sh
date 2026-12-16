#!/usr/bin/env bash
# Second Brain bootstrap for macOS and Linux: installs without Git being
# present first (Mission 183-C01, Decision 142112 point 5 -- mirror of
# bootstrap.ps1).
#
# The published line used to start with `git clone`. This script is what
# the published line now downloads and runs:
#   1. if git is not on PATH:
#      - Linux: downloads the pinned static Git named in
#        tools/prerequisites.sh (read from the same origin as this script,
#        never copied here), checks its SHA-256 and extracts it where
#        install.sh's prerequisites step looks for it
#        ($HOME/.local/share/second-brain/git-linux64, or under
#        --test-root/profile in test mode);
#      - macOS: Git comes with Apple's Command Line Tools; the request is
#        made (Apple's own dialog, no administrator password) and the
#        bootstrap asks to run the line again once they are installed;
#   2. brings <target> to --ref with that git, PATH untouched: a fresh
#      clone when the folder is absent, otherwise fetch + checkout on the
#      clone already there, with HEAD proven equal to --ref (Mission
#      185-C01, gate 1 -- a leftover temp clone used to be installed as is);
#   3. runs the cloned install.sh --source <target>, which adds Git to the
#      user's PATH itself.
# Nothing here uses sudo.
#
# Published line (INSTALL.md):
#   curl -fsSL https://raw.githubusercontent.com/glintbloom-works/second-brain-install/main/v0.2.9/bootstrap.sh | bash
#
# usage: bootstrap.sh [--ref <tag-or-branch>] [--repo-url <url-or-path>]
#                     [--raw-base <url-or-directory>] [--target <dir>]
#                     [--access github|key] [--key-file <path>]
#                     [--answers-file <path>] [--test-mode --test-root <dir>]
#                     [--stop-after-step <name>]
#
# --stop-after-step bootstrapAccess and bootstrapClone stop this script itself
# (test only): after the access is set (prints the URL), after the clone
# (prints the clone's path and HEAD); any other value goes to install.sh.
# SB_BOOTSTRAP_INPUT=<file> answers the questions, one line each, and
# SB_BOOTSTRAP_PLATFORM=<uname -s>/<uname -m> overrides the platform (test only).

set -u

REF="v0.2.9"
ACCESS=""
KEY_FILE=""
REPO_URL="https://github.com/glintbloom-works/second-brain.git"
RAW_BASE=""
TARGET=""
ANSWERS_FILE=""
TEST_MODE=0
TEST_ROOT=""
STOP_AFTER_STEP=""

stop() {
  echo "Second Brain bootstrap stopped: $1"
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --ref) REF="${2:-}"; shift 2 ;;
    --repo-url) REPO_URL="${2:-}"; shift 2 ;;
    --raw-base) RAW_BASE="${2:-}"; shift 2 ;;
    --access) ACCESS="${2:-}"; shift 2 ;;
    --key-file) KEY_FILE="${2:-}"; shift 2 ;;
    --target) TARGET="${2:-}"; shift 2 ;;
    --answers-file) ANSWERS_FILE="${2:-}"; shift 2 ;;
    --test-mode) TEST_MODE=1; shift ;;
    --test-root) TEST_ROOT="${2:-}"; shift 2 ;;
    # Test-only, relayed as is to install.sh (same plumbing as
    # --test-mode): tests/test-bootstrap-stale-temp-clone.sh measures the clone
    # step on three systems without paying for a full installation per
    # system.
    --stop-after-step) STOP_AFTER_STEP="${2:-}"; shift 2 ;;
    *) stop "unknown argument: $1" ;;
  esac
done

if [ "$TEST_MODE" = "1" ] && [ -z "$TEST_ROOT" ]; then
  stop "--test-root is required with --test-mode."
fi
# The public install repository (Mission 382): one folder per version; the
# clients' repository itself is private.
[ -n "$RAW_BASE" ] || RAW_BASE="https://raw.githubusercontent.com/glintbloom-works/second-brain-install/main/$REF"
if [ "$TEST_MODE" = "1" ]; then
  PROFILE_ROOT="$TEST_ROOT/profile"
  [ -n "$TARGET" ] || TARGET="$TEST_ROOT/second-brain-install"
else
  PROFILE_ROOT="$HOME"
  # Declared temporary folder (Mission 234): this script runs before any Vault
  # is on the machine and cannot load tools/lib/tmp.sh; it applies the same rule
  # inline -- SB_TMP, else <system temporary folder>/second-brain.
  [ -n "$TARGET" ] || TARGET="${SB_TMP:-${TMPDIR:-/tmp}/second-brain}/second-brain-install"
fi

fetch() {
  # $1 = path relative to RAW_BASE, $2 = destination file.
  if [ -d "$RAW_BASE" ]; then
    cp "$RAW_BASE/$1" "$2"
  else
    curl -fsSL -o "$2" "$RAW_BASE/$1"
  fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'  # portability: guarded by command -v
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

GIT_BIN=""
if command -v git >/dev/null 2>&1; then
  GIT_BIN="$(command -v git)"
elif [ "$(uname -s)" = "Darwin" ]; then
  xcode-select --install >/dev/null 2>&1 || true
  stop "Git comes with Apple's Command Line Tools: finish the installation Apple just offered, then run the same line again."
else
  TOOLS_ROOT="$PROFILE_ROOT/.local/share/second-brain"
  GIT_ROOT="$TOOLS_ROOT/git-linux64"
  mkdir -p "$TOOLS_ROOT/downloads" || stop "cannot create $TOOLS_ROOT"
  PREREQ_COPY="$TOOLS_ROOT/downloads/prerequisites.sh"
  fetch "tools/prerequisites.sh" "$PREREQ_COPY" || stop "cannot read tools/prerequisites.sh from $RAW_BASE"
  ASSET="$(sed -n 's/^SB_GIT_LINUX64_ASSET="\(.*\)"$/\1/p' "$PREREQ_COPY")"
  URL="$(sed -n 's/^SB_GIT_LINUX64_URL="\(.*\)"$/\1/p' "$PREREQ_COPY")"
  SHA="$(sed -n 's/^SB_GIT_LINUX64_SHA256="\(.*\)"$/\1/p' "$PREREQ_COPY")"
  [ -n "$ASSET" ] && [ -n "$URL" ] && [ -n "$SHA" ] || stop "the pinned Git entry could not be read from tools/prerequisites.sh"
  ARCHIVE="$TOOLS_ROOT/downloads/$ASSET"
  if [ ! -f "$ARCHIVE" ] || [ "$(sha256_of "$ARCHIVE")" != "$SHA" ]; then
    echo "Downloading Git (static build, into your profile)..."
    curl -fsSL -o "$ARCHIVE" "$URL" || stop "Git download failed: $URL"
  fi
  ACTUAL="$(sha256_of "$ARCHIVE")"
  [ "$ACTUAL" = "$SHA" ] || stop "the downloaded Git archive does not match its pinned SHA-256 (expected $SHA, got $ACTUAL)."
  if [ ! -x "$GIT_ROOT/git" ]; then
    mkdir -p "$GIT_ROOT"
    tar -xzf "$ARCHIVE" -C "$GIT_ROOT" || stop "Git could not be extracted into $GIT_ROOT"
    chmod +x "$GIT_ROOT"/* 2>/dev/null || true
  fi
  [ -x "$GIT_ROOT/git" ] || stop "git is missing after extraction: $GIT_ROOT/git"
  GIT_BIN="$GIT_ROOT/git"
fi

# Two spellings of the SAME origin must not read as two
# origins: a test clone is given by a path, a URL carries or not
# its .git suffix and a trailing slash. Under Git Bash (Windows), the
# comparison ignores case, like the file system.
normalize_repo_url() {
  NRU_V="$(printf '%s' "$1" | tr '\\' '/')"
  while [ "${NRU_V%/}" != "$NRU_V" ]; do NRU_V="${NRU_V%/}"; done
  NRU_V="${NRU_V%.git}"
  while [ "${NRU_V%/}" != "$NRU_V" ]; do NRU_V="${NRU_V%/}"; done
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) printf '%s' "$NRU_V" | tr '[:upper:]' '[:lower:]' ;;
    *) printf '%s' "$NRU_V" ;;
  esac
}

# canon_dir <path>: canonical form of a local FOLDER, or nothing if
# the argument is not one. Under Git Bash, `/tmp/x` and
# `C:/Users/.../Temp/x` are the same folder under two names, and
# `git clone` records the origin in the native form while the line
# may have given it in the POSIX form: without this step, the same folder would
# read as two repositories and the line would refuse wrongly (measured by
# tests/test-bootstrap-stale-temp-clone.sh).
canon_dir() {
  [ -d "$1" ] || return 1
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1" 2>/dev/null | tr -d '\r' | tr '[:upper:]' '[:lower:]'
  else
    (cd "$1" 2>/dev/null && pwd -P)
  fi
}

# same_repo_url <origin read> <origin requested>: 0 if both name the
# same repository. Text comparison first (the ordinary case: a URL),
# then folder comparison when both are local.
same_repo_url() {
  [ "$(normalize_repo_url "$1")" = "$(normalize_repo_url "$2")" ] && return 0
  SRU_A="$(canon_dir "$1")" || return 1
  SRU_B="$(canon_dir "$2")" || return 1
  [ -n "$SRU_A" ] && [ "$SRU_A" = "$SRU_B" ]
}

# --- Access to the private clients' repository (Mission 382) ---
# The clients' repository is private. The script asks once whether a key file
# was received: yes, a read-only deploy key behind a `Host second-brain.github`
# block at the head of ~/.ssh/config (the installer carries the origin over,
# so updates use the key too); no, the client's GitHub account, through Git
# Credential Manager (pinned in tools/prerequisites.sh, device code on
# github.com/login/device). --access / --key-file answer in advance; the
# question is asked only for the default repository.
DEFAULT_REPO_URL="https://github.com/glintbloom-works/second-brain.git"
KEY_HOST_ALIAS="second-brain.github"
KEY_MARKER="# Second Brain key access"
# GitHub's SSH host keys, from https://api.github.com/meta (2026-12-15);
# UpdateHostKeys in the block replaces them if GitHub rotates a key.
GITHUB_HOST_KEYS='github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
github.com ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=
github.com ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk='
INPUT_INDEX=0

# stop_sub <reason>: stop from inside a command substitution, where the
# standard output is captured: the reason goes to the standard error.
stop_sub() {
  echo "Second Brain bootstrap stopped: $1" >&2
  exit 1
}

# ask <prompt>: one answer into ASK_VALUE, from SB_BOOTSTRAP_INPUT (tests,
# one line per answer), else the terminal (under `curl | bash` the standard
# input is the script itself). No terminal: stop, naming the two options.
ask() {
  echo "$1" >&2
  ASK_VALUE=""
  if [ -n "${SB_BOOTSTRAP_INPUT:-}" ]; then
    INPUT_INDEX=$((INPUT_INDEX + 1))
    ASK_LINES="$(wc -l < "$SB_BOOTSTRAP_INPUT" | tr -d ' ')"
    [ "$INPUT_INDEX" -le "$ASK_LINES" ] || stop "no answer left in SB_BOOTSTRAP_INPUT."
    ASK_VALUE="$(sed -n "${INPUT_INDEX}p" "$SB_BOOTSTRAP_INPUT" | tr -d '\r')"
    return 0
  fi
  ASK_TTY="${SB_BOOTSTRAP_TTY:-/dev/tty}"
  if { : < "$ASK_TTY"; } 2>/dev/null; then
    IFS= read -r ASK_VALUE < "$ASK_TTY" || ASK_VALUE=""
    return 0
  fi
  stop "no terminal to ask whether you received a key file: run the line again with --access github (your GitHub account) or --key-file <file> (the key file you received)."
}

# github_slug <url>: <owner>/<repo> of a GitHub HTTPS or SSH address, else empty.
github_slug() {
  printf '%s' "$1" | sed -n -E 's#^(https://github\.com/|git@[^:]+:)([^/]+/[^/]+)$#\2#p' | sed -E 's#/$##; s#\.git$##'
}

# set_key_access <key file> <slug>: the key, the pinned host keys, the block at
# the head of ~/.ssh/config; prints the clone address that goes through the key.
set_key_access() {
  SSH_DIR="$PROFILE_ROOT/.ssh"
  mkdir -p "$SSH_DIR" || stop_sub "cannot create $SSH_DIR"
  chmod 700 "$SSH_DIR" 2>/dev/null || true
  cp "$1" "$SSH_DIR/second-brain_ed25519" || stop_sub "cannot copy the key into $SSH_DIR"
  chmod 600 "$SSH_DIR/second-brain_ed25519" 2>/dev/null || true
  printf '%s\n' "$GITHUB_HOST_KEYS" > "$SSH_DIR/second-brain_known_hosts"
  CONFIG="$SSH_DIR/config"
  if [ ! -f "$CONFIG" ] || ! grep -qF "$KEY_MARKER" "$CONFIG"; then
    {
      printf '%s\n' "$KEY_MARKER" "Host $KEY_HOST_ALIAS" "  HostName github.com" "  User git" \
        "  IdentityFile ~/.ssh/second-brain_ed25519" "  IdentitiesOnly yes" "  HostKeyAlias github.com" \
        "  UserKnownHostsFile ~/.ssh/second-brain_known_hosts" "  StrictHostKeyChecking yes" \
        "  UpdateHostKeys yes" ""
      if [ -f "$CONFIG" ]; then cat "$CONFIG"; fi
    } > "$CONFIG.second-brain-new" || stop_sub "cannot write $CONFIG"
    mv "$CONFIG.second-brain-new" "$CONFIG" || stop_sub "cannot write $CONFIG"
    chmod 600 "$CONFIG" 2>/dev/null || true
  fi
  printf 'git@%s:%s.git\n' "$KEY_HOST_ALIAS" "$2"
}

# set_account_access: on macOS and Linux, Git Credential Manager pinned in
# tools/prerequisites.sh, set in the client's global Git settings for
# https://github.com only (the installed Vault inherits only the origin, so a
# setting local to this clone would not serve updates). Never a plain-text
# store: the token covers every private repository of the account.
set_account_access() {
  PLATFORM="${SB_BOOTSTRAP_PLATFORM:-$(uname -s)/$(uname -m)}"
  case "$PLATFORM" in
    MINGW*|MSYS*|CYGWIN*) return 0 ;;  # Git for Windows carries its own Credential Manager
    Darwin/x86_64) GCM_KEY=OSX_X64 ;;
    Darwin/arm64) GCM_KEY=OSX_ARM64 ;;
    Linux/x86_64) GCM_KEY=LINUX_X64 ;;
    Linux/aarch64|Linux/arm64) GCM_KEY=LINUX_ARM64 ;;
    *) stop "no pinned Git Credential Manager for $PLATFORM: run the line again with --key-file <file>." ;;
  esac
  GCM_TOOLS="$PROFILE_ROOT/.local/share/second-brain"
  mkdir -p "$GCM_TOOLS/downloads" || stop "cannot create $GCM_TOOLS"
  GCM_PREREQ="$GCM_TOOLS/downloads/prerequisites.sh"
  fetch "tools/prerequisites.sh" "$GCM_PREREQ" || stop "cannot read tools/prerequisites.sh from $RAW_BASE"
  GCM_ASSET="$(sed -n "s/^SB_GCM_${GCM_KEY}_ASSET=\"\(.*\)\"$/\1/p" "$GCM_PREREQ" | tr -d '\r')"
  GCM_URL="$(sed -n "s/^SB_GCM_${GCM_KEY}_URL=\"\(.*\)\"$/\1/p" "$GCM_PREREQ" | tr -d '\r')"
  GCM_SHA="$(sed -n "s/^SB_GCM_${GCM_KEY}_SHA256=\"\(.*\)\"$/\1/p" "$GCM_PREREQ" | tr -d '\r')"
  [ -n "$GCM_ASSET" ] && [ -n "$GCM_URL" ] && [ -n "$GCM_SHA" ] \
    || stop "the pinned Git Credential Manager entry could not be read from tools/prerequisites.sh"
  GCM_ARCHIVE="$GCM_TOOLS/downloads/$GCM_ASSET"
  if [ ! -f "$GCM_ARCHIVE" ] || [ "$(sha256_of "$GCM_ARCHIVE")" != "$GCM_SHA" ]; then
    echo "Downloading Git Credential Manager (into your profile)..."
    curl -fsSL -o "$GCM_ARCHIVE" "$GCM_URL" || stop "Git Credential Manager download failed: $GCM_URL"
  fi
  GCM_ACTUAL="$(sha256_of "$GCM_ARCHIVE")"
  [ "$GCM_ACTUAL" = "$GCM_SHA" ] \
    || stop "the downloaded Git Credential Manager archive does not match its pinned SHA-256 (expected $GCM_SHA, got $GCM_ACTUAL)."
  GCM_ROOT="$GCM_TOOLS/gcm"
  mkdir -p "$GCM_ROOT" && tar -xzf "$GCM_ARCHIVE" -C "$GCM_ROOT" \
    || stop "Git Credential Manager could not be extracted into $GCM_ROOT"
  GCM_BIN="$GCM_ROOT/git-credential-manager"
  [ -x "$GCM_BIN" ] || stop "git-credential-manager is missing after extraction: $GCM_BIN"
  case "$PLATFORM" in
    Darwin/*) GCM_STORE=keychain ;;
    *) if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then GCM_STORE=secretservice; else GCM_STORE=cache; fi ;;
  esac
  GCM_SCOPE="credential.https://github.com"
  "$GIT_BIN" config --global --unset-all "$GCM_SCOPE.helper" 2>/dev/null || true
  "$GIT_BIN" config --global --add "$GCM_SCOPE.helper" "" || stop "cannot write your Git settings"
  "$GIT_BIN" config --global --add "$GCM_SCOPE.helper" "$GCM_BIN" || stop "cannot write your Git settings"
  "$GIT_BIN" config --global "$GCM_SCOPE.gitHubAuthModes" device
  "$GIT_BIN" config --global credential.credentialStore "$GCM_STORE"
  if [ "$GCM_STORE" = "cache" ]; then
    "$GIT_BIN" config --global credential.cacheOptions "--timeout 86400"
    echo "No desktop key ring here: your GitHub sign-in is kept in memory for 24 hours. On a server, a key file (--key-file) is the better way."
  fi
  echo "Git Credential Manager set for https://github.com in your Git settings ($GCM_STORE store): GitHub will show a code to type on https://github.com/login/device."
}

if [ -n "$KEY_FILE" ] && [ -z "$ACCESS" ]; then ACCESS=key; fi
if [ -z "$ACCESS" ] && same_repo_url "$REPO_URL" "$DEFAULT_REPO_URL"; then
  ask "As-tu reçu un fichier clé ? / Have you received a key file? [o/N]"
  case "$(printf '%s' "$ASK_VALUE" | tr -d ' ' | tr '[:upper:]' '[:lower:]')" in
    o|oui|y|yes)
      ACCESS=key
      if [ -z "$KEY_FILE" ]; then ask "Chemin du fichier clé / Path of the key file"; KEY_FILE="$ASK_VALUE"; fi ;;
    *) ACCESS=github ;;
  esac
fi
ORIG_HOME="${HOME:-}"
ORIG_GIT_CONFIG_GLOBAL="${GIT_CONFIG_GLOBAL-__unset__}"
if [ "$TEST_MODE" = "1" ]; then
  # The simulated profile is the home of every Git and ssh command here: ssh
  # finds ~/.ssh/config there by itself, as on a client's machine.
  export HOME="$PROFILE_ROOT"
  export GIT_CONFIG_GLOBAL="$PROFILE_ROOT/.gitconfig"
fi
GIT_EXTRA=""
case "$ACCESS" in
  key)
    SLUG="$(github_slug "$REPO_URL")"
    [ -n "$SLUG" ] || stop "a key file works only with a GitHub repository, not '$REPO_URL'."
    KEY_FILE="$(printf '%s' "$KEY_FILE" | sed -E "s/^[[:space:]\"']+//; s/[[:space:]\"']+\$//")"
    [ -n "$KEY_FILE" ] && [ -f "$KEY_FILE" ] || stop "key file not found: '$KEY_FILE'."
    REPO_URL="$(set_key_access "$KEY_FILE" "$SLUG")" || exit 1
    echo "Key access set: $REPO_URL (key in $PROFILE_ROOT/.ssh/second-brain_ed25519)."
    # A GIT_SSH or core.sshCommand of the machine would bypass the key.
    unset GIT_SSH GIT_SSH_COMMAND
    GIT_EXTRA="core.sshCommand=ssh"
    CLONE_HELP="With a key file: the key may have been withdrawn, or a GIT_SSH / core.sshCommand of this computer bypasses it; ask for a new key." ;;
  github)
    set_account_access
    CLONE_HELP="With your GitHub account: accept the invitation first (e-mail, or https://github.com/$(github_slug "$REPO_URL")/invitations) and sign in with the invited account." ;;
  "") CLONE_HELP="" ;;
  *) stop "--access is github or key, not '$ACCESS'." ;;
esac
if [ "$STOP_AFTER_STEP" = "bootstrapAccess" ]; then
  echo "BOOTSTRAP-ACCESS ${ACCESS:-none} $REPO_URL"
  exit 0
fi
# git_run <args>: git with the access settings of this run.
git_run() {
  if [ -n "$GIT_EXTRA" ]; then "$GIT_BIN" -c "$GIT_EXTRA" "$@"; else "$GIT_BIN" "$@"; fi
}


if [ -d "$TARGET/.git" ]; then
  # A clone ALREADY present is the ordinary case of a machine that has already
  # run the published line: the temporary folder survives from one time to the next.
  # Until Mission 185-C01 this whole block was skipped as soon as .git
  # existed, and the installer ran the commit that this forgotten folder
  # was on -- measured on the Owner's machine (capture
  # 2026-09-17-144137, door 1): a commit older than any tag,
  # installed with a clean verdict. The folder is now brought to
  # --ref: same origin, fetch, checkout, then HEAD proven equal to --ref.
  # Never --force, never a deletion: a mismatch refuses and names the
  # folder to move aside.
  # `config --get` rather than `remote get-url`: silent when the remote
  # is missing (code 1, nothing on standard error).
  EXISTING_ORIGIN="$("$GIT_BIN" -C "$TARGET" config --get remote.origin.url 2>/dev/null | head -n 1)"
  if ! same_repo_url "$EXISTING_ORIGIN" "$REPO_URL"; then
    stop "$TARGET is a clone of '$EXISTING_ORIGIN', not of '$REPO_URL'; move $TARGET aside and run the line again."
  fi
  git_run -C "$TARGET" fetch --quiet --tags origin \
    || stop "git fetch of $REPO_URL failed in $TARGET; move $TARGET aside and run the line again. $CLONE_HELP"
  # A tag first, then the tracking branch, then a commit
  # id: a stale LOCAL branch named `main` must never
  # prevail over what the fetch just brought back.
  WANTED=""
  for CANDIDATE in "refs/tags/$REF^{commit}" "refs/remotes/origin/$REF^{commit}" "$REF^{commit}"; do
    WANTED="$("$GIT_BIN" -C "$TARGET" rev-parse --verify --quiet "$CANDIDATE" | head -n 1)"
    [ -n "$WANTED" ] && break
  done
  [ -n "$WANTED" ] || stop "$REF does not exist in $REPO_URL; nothing was installed."
  "$GIT_BIN" -C "$TARGET" -c advice.detachedHead=false checkout --quiet --detach "$WANTED" \
    || stop "$REF could not be checked out in $TARGET; move $TARGET aside and run the line again."
  HEAD_NOW="$("$GIT_BIN" -C "$TARGET" rev-parse HEAD | head -n 1)"
  [ "$HEAD_NOW" = "$WANTED" ] \
    || stop "$TARGET is at $HEAD_NOW, not at $REF ($WANTED); move $TARGET aside and run the line again."
else
  [ -e "$TARGET" ] && stop "$TARGET exists but is not a Git repository; move it aside and run the line again."
  # --no-checkout, then checkout: --ref may be a branch, a tag or a commit
  # id (CI plays the exact commit under test), which `clone --branch`
  # does not accept.
  git_run clone --quiet --no-checkout "$REPO_URL" "$TARGET" || stop "git clone of $REPO_URL failed. $CLONE_HELP"
  "$GIT_BIN" -C "$TARGET" -c advice.detachedHead=false checkout --quiet "$REF" \
    || stop "$REF could not be checked out from $REPO_URL."
fi

if [ "$STOP_AFTER_STEP" = "bootstrapClone" ]; then
  echo "BOOTSTRAP-CLONE $(cd "$TARGET" && pwd) $("$GIT_BIN" -C "$TARGET" rev-parse HEAD | head -n 1)"
  exit 0
fi

if [ "$TEST_MODE" = "1" ]; then
  export HOME="$ORIG_HOME"
  if [ "$ORIG_GIT_CONFIG_GLOBAL" = "__unset__" ]; then unset GIT_CONFIG_GLOBAL; else export GIT_CONFIG_GLOBAL="$ORIG_GIT_CONFIG_GLOBAL"; fi
fi
set -- --source "$TARGET"
[ -n "$ANSWERS_FILE" ] && set -- "$@" --answers-file "$ANSWERS_FILE"
[ "$TEST_MODE" = "1" ] && set -- "$@" --test-mode --test-root "$TEST_ROOT"
[ -n "$STOP_AFTER_STEP" ] && set -- "$@" --stop-after-step "$STOP_AFTER_STEP"
# Keyboard (Mission 221, A-220-1): under `curl ... | bash` the standard input
# of this script is the pipe that carries the script itself, and install.sh
# used to inherit it. When the standard input is not a terminal and the
# controlling terminal opens, install.sh reads the keyboard. Without a
# terminal (CI, tests, a job) or with an answers file, the input is kept.
# SB_BOOTSTRAP_TTY names another device: test-only (tests/test-bootstrap-keyboard.sh).
TTY_DEVICE="${SB_BOOTSTRAP_TTY:-/dev/tty}"
if [ -z "$ANSWERS_FILE" ] && [ ! -t 0 ] && { : < "$TTY_DEVICE"; } 2>/dev/null; then
  bash "$TARGET/install.sh" "$@" < "$TTY_DEVICE"
else
  bash "$TARGET/install.sh" "$@"
fi
exit $?
