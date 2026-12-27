#!/usr/bin/env bash
# Install Go + XGo for Inflowenger XGo plugins (Linux / macOS).
#
# Usage:
#   ./scripts/install.sh
#   ./scripts/install.sh --force          # reinstall even if already present
#   curl -fsSL .../scripts/install.sh | bash
#
# Env:
#   GO_VERSION   default: 1.27.5
#   XGO_VERSION  default: 1.8.0
#   ASSUME_YES=1 non-interactive (skip prompts)

set -euo pipefail

GO_VERSION="${GO_VERSION:-1.27.5}"
XGO_VERSION="${XGO_VERSION:-1.8.0}"
MIN_GO_MAJOR=1
MIN_GO_MINOR=27
FORCE=0
ASSUME_YES="${ASSUME_YES:-0}"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32mOK\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

for arg in "$@"; do
  case "$arg" in
    --force|-f) FORCE=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    --help|-h)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *) die "unknown flag: $arg (try --help)" ;;
  esac
done

confirm() {
  local prompt="$1"
  if [[ "$ASSUME_YES" == "1" ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    die "non-interactive shell; pass --yes or ASSUME_YES=1"
  fi
  read -r -p "$prompt [y/N] " ans
  [[ "$ans" =~ ^[Yy]$ ]]
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

os="$(uname -s | tr '[:upper:]' '[:lower:]')"
arch_raw="$(uname -m)"
case "$arch_raw" in
  x86_64|amd64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  i386|i686) arch=386 ;;
  *) die "unsupported architecture: $arch_raw" ;;
esac

case "$os" in
  linux|darwin) ;;
  *) die "this script supports Linux and macOS; on Windows use scripts/install.ps1" ;;
esac

tmpdir="$(mktemp -d)"
cleanup() { rm -rf "$tmpdir"; }
trap cleanup EXIT

ensure_path_line() {
  local line="$1"
  local file="$2"
  touch "$file"
  if ! grep -Fqx "$line" "$file" 2>/dev/null; then
    printf '\n# Inflowenger XGo tooling\n%s\n' "$line" >>"$file"
    ok "appended PATH to $file"
  fi
}

# --- Go ------------------------------------------------------------------

go_meets_min() {
  command -v go >/dev/null 2>&1 || return 1
  local ver
  ver="$(go env GOVERSION 2>/dev/null || go version | awk '{print $3}')"
  ver="${ver#go}"
  local major minor
  major="${ver%%.*}"
  minor="${ver#*.}"
  minor="${minor%%.*}"
  [[ "$major" -gt "$MIN_GO_MAJOR" ]] || {
    [[ "$major" -eq "$MIN_GO_MAJOR" && "$minor" -ge "$MIN_GO_MINOR" ]]
  }
}

install_go() {
  if go_meets_min && [[ "$FORCE" -eq 0 ]]; then
    ok "Go already installed: $(go version)"
    return 0
  fi

  need_cmd curl
  need_cmd tar

  local go_os="$os"
  local archive="go${GO_VERSION}.${go_os}-${arch}.tar.gz"
  local url="https://go.dev/dl/${archive}"
  local dest="/usr/local"

  log "Installing Go ${GO_VERSION} (${go_os}/${arch})"
  curl -fsSL "$url" -o "$tmpdir/$archive"

  if [[ -w "$dest" ]]; then
    rm -rf "$dest/go"
    tar -C "$dest" -xzf "$tmpdir/$archive"
  else
    confirm "Install Go into $dest/go (needs sudo)?" || die "aborted Go install"
    sudo rm -rf "$dest/go"
    sudo tar -C "$dest" -xzf "$tmpdir/$archive"
  fi

  export PATH="/usr/local/go/bin:${PATH:-}"
  ensure_path_line 'export PATH="/usr/local/go/bin:$PATH"' "${HOME}/.profile"
  if [[ -f "${HOME}/.bashrc" ]]; then
    ensure_path_line 'export PATH="/usr/local/go/bin:$PATH"' "${HOME}/.bashrc"
  fi
  if [[ -f "${HOME}/.zshrc" ]]; then
    ensure_path_line 'export PATH="/usr/local/go/bin:$PATH"' "${HOME}/.zshrc"
  fi

  command -v go >/dev/null 2>&1 || die "go not on PATH after install; open a new shell or: export PATH=/usr/local/go/bin:\$PATH"
  ok "Go installed: $(go version)"
}

# --- XGo -----------------------------------------------------------------

xgo_ok() {
  command -v xgo >/dev/null 2>&1 || return 1
  xgo version >/dev/null 2>&1
}

install_xgo_brew() {
  need_cmd brew
  log "Installing XGo via Homebrew"
  brew install xgo
}

install_xgo_apt() {
  log "Installing XGo via apt (pkgs.xgo.dev)"
  if [[ "$ASSUME_YES" == "1" ]] || confirm "Add pkgs.xgo.dev apt repo and install xgo (needs sudo)?"; then
    echo "deb [trusted=yes] https://pkgs.xgo.dev/apt/ /" | sudo tee /etc/apt/sources.list.d/goplus.list >/dev/null
    sudo apt-get update -y
    sudo apt-get install -y xgo
    return 0
  fi
  return 1
}

install_xgo_yum() {
  log "Installing XGo via yum (pkgs.xgo.dev)"
  if [[ "$ASSUME_YES" == "1" ]] || confirm "Add pkgs.xgo.dev yum repo and install xgo (needs sudo)?"; then
    sudo tee /etc/yum.repos.d/goplus.repo >/dev/null <<'EOF'
[goplus]
name=XGo Repo
baseurl=https://pkgs.xgo.dev/yum/
enabled=1
gpgcheck=0
EOF
    sudo yum install -y xgo
    return 0
  fi
  return 1
}

install_xgo_tarball() {
  need_cmd curl
  need_cmd tar

  local xgo_os="$os"
  local archive="xgo${XGO_VERSION}.${xgo_os}-${arch}.tar.gz"
  local url="https://github.com/goplus/xgo/releases/download/v${XGO_VERSION}/${archive}"
  local prefix="${HOME}/.local"

  log "Installing XGo ${XGO_VERSION} from GitHub release into ${prefix}"
  mkdir -p "$prefix"
  curl -fsSL "$url" -o "$tmpdir/$archive"
  tar -C "$tmpdir" -xzf "$tmpdir/$archive"

  # Release layouts vary: bin/xgo, or xgo at top level, or nested dir.
  local bin=""
  if [[ -x "$tmpdir/bin/xgo" ]]; then
    bin="$tmpdir/bin/xgo"
  elif [[ -x "$tmpdir/xgo" ]]; then
    bin="$tmpdir/xgo"
  else
    bin="$(find "$tmpdir" -type f -name xgo -perm -u+x 2>/dev/null | head -n1 || true)"
  fi
  [[ -n "$bin" ]] || die "could not find xgo binary inside $archive"

  mkdir -p "$prefix/bin"
  install -m 755 "$bin" "$prefix/bin/xgo"
  # Companion `gop` if present next to xgo
  local gop_src
  gop_src="$(dirname "$bin")/gop"
  if [[ -x "$gop_src" ]]; then
    install -m 755 "$gop_src" "$prefix/bin/gop"
  fi

  export PATH="${prefix}/bin:${PATH:-}"
  ensure_path_line 'export PATH="$HOME/.local/bin:$PATH"' "${HOME}/.profile"
  if [[ -f "${HOME}/.bashrc" ]]; then
    ensure_path_line 'export PATH="$HOME/.local/bin:$PATH"' "${HOME}/.bashrc"
  fi
  if [[ -f "${HOME}/.zshrc" ]]; then
    ensure_path_line 'export PATH="$HOME/.local/bin:$PATH"' "${HOME}/.zshrc"
  fi
}

install_xgo() {
  if xgo_ok && [[ "$FORCE" -eq 0 ]]; then
    ok "XGo already installed: $(xgo version 2>/dev/null | head -n1)"
    return 0
  fi

  if command -v brew >/dev/null 2>&1; then
    install_xgo_brew && xgo_ok && { ok "XGo installed: $(xgo version | head -n1)"; return 0; }
  fi

  if [[ "$os" == "linux" ]]; then
    if command -v apt-get >/dev/null 2>&1; then
      install_xgo_apt && xgo_ok && { ok "XGo installed: $(xgo version | head -n1)"; return 0; }
    fi
    if command -v yum >/dev/null 2>&1 || command -v dnf >/dev/null 2>&1; then
      install_xgo_yum && xgo_ok && { ok "XGo installed: $(xgo version | head -n1)"; return 0; }
    fi
  fi

  install_xgo_tarball
  command -v xgo >/dev/null 2>&1 || die "xgo not on PATH after install; open a new shell or: export PATH=\$HOME/.local/bin:\$PATH"
  ok "XGo installed: $(xgo version | head -n1)"
}

# --- main ----------------------------------------------------------------

log "Inflowenger XGo toolchain installer"
log "OS=${os} arch=${arch}  Go>=${MIN_GO_MAJOR}.${MIN_GO_MINOR}  XGo~${XGO_VERSION}"

install_go
install_xgo

# GOPATH/bin for go install tools
if command -v go >/dev/null 2>&1; then
  gopath_bin="$(go env GOPATH)/bin"
  export PATH="${gopath_bin}:${PATH:-}"
  ensure_path_line 'export PATH="$(go env GOPATH)/bin:$PATH"' "${HOME}/.profile"
fi

cat <<EOF

$(ok "Toolchain ready")
  $(go version 2>/dev/null || echo 'go: not found')
  $(xgo version 2>/dev/null | head -n1 || echo 'xgo: not found')

Next:
  1. Open a new terminal (so PATH updates apply), or:
       export PATH="/usr/local/go/bin:\$HOME/.local/bin:\$(go env GOPATH)/bin:\$PATH"
  2. Scaffold a plugin:
       ./scripts/new-plugin.sh my-plugin
  3. Put PLUGIN_ID / INFRA_CRED / INFRA_URL in .env.inflow
  4. Run:
       cd my-plugin && xgo run .

EOF
