#!/usr/bin/env bash
# Scaffold a new Inflowenger XGo plugin inside this repo (easiest path).
#
# Usage:
#   ./scripts/new-plugin.sh my-plugin
#   ./scripts/new-plugin.sh my-plugin --author "you"
#   ./scripts/new-plugin.sh my-plugin --standalone --module github.com/you/my-plugin
#
# Default: same module as this repo (like examples/echo) — run from repo root:
#   xgo run ./plugins/my-plugin
#
# --standalone: own go.mod + go.work entry (for shipping a separate module later)
#
# Requires: go, xgo (run ./scripts/install.sh first)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMPLATE="$ROOT/templates/plugin"

NAME=""
OUT=""
MODULE=""
AUTHOR="${USER:-you}"
STANDALONE=0

die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32mOK\033[0m  %s\n' "$*"; }

usage() {
  sed -n '2,16p' "$0"
  exit 0
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --module)
      MODULE="${2:-}"; shift 2 || die "--module needs a value" ;;
    --author)
      AUTHOR="${2:-}"; shift 2 || die "--author needs a value" ;;
    --standalone)
      STANDALONE=1; shift ;;
    --help|-h) usage ;;
    -*)
      die "unknown flag: $1" ;;
    *)
      if [[ -z "$NAME" ]]; then
        NAME="$1"
      elif [[ -z "$OUT" ]]; then
        OUT="$1"
      else
        die "unexpected argument: $1"
      fi
      shift
      ;;
  esac
done

[[ -n "$NAME" ]] || die "usage: $0 <name> [outdir] [--author you] [--standalone] [--module path]"
command -v go >/dev/null 2>&1 || die "go not found — run ./scripts/install.sh"
command -v xgo >/dev/null 2>&1 || die "xgo not found — run ./scripts/install.sh"
[[ -d "$TEMPLATE" ]] || die "missing template at $TEMPLATE"

INTRO_NAME="$(printf '%s' "$NAME" | tr '[:lower:]' '[:upper:]' | tr '-' '.' | tr -cs 'A-Z0-9._' '.')"
INTRO_NAME="$(printf '%s' "$INTRO_NAME" | sed -e 's/\.\.*/./g' -e 's/^\.//' -e 's/\.$//')"
[[ -n "$INTRO_NAME" ]] || INTRO_NAME="MY.PLUGIN"

if [[ -z "$OUT" ]]; then
  OUT="$ROOT/plugins/$NAME"
fi
if [[ -z "$MODULE" ]]; then
  MODULE="github.com/example/$NAME"
fi

[[ ! -e "$OUT" ]] || die "target already exists: $OUT"
mkdir -p "$OUT"

sed -e "s/{{PLUGIN_NAME}}/${INTRO_NAME}/g" \
    -e "s/{{AUTHOR}}/${AUTHOR}/g" \
    "$TEMPLATE/main.xgo" >"$OUT/main.xgo"
cp "$TEMPLATE/env.inflow.example" "$OUT/.env.inflow.example"
cp "$TEMPLATE/gitignore" "$OUT/.gitignore"
if [[ ! -f "$OUT/.env.inflow" ]]; then
  cp "$OUT/.env.inflow.example" "$OUT/.env.inflow"
fi

rel_from_root="$(realpath --relative-to="$ROOT" "$OUT" 2>/dev/null || echo "plugins/$NAME")"

if [[ "$STANDALONE" -eq 1 ]]; then
  log "standalone module: $MODULE"
  (
    cd "$OUT"
    go mod init "$MODULE" >/dev/null

    cat >deps.go <<'EOF'
package main

import (
	_ "github.com/Inflowenger/go-plugin-sdk/sdkv1"
	_ "github.com/inflowenger/xgo-plugin-sdk/xgosdk"
)
EOF

    cat >>go.mod <<EOF

require github.com/inflowenger/xgo-plugin-sdk v0.0.0

replace github.com/inflowenger/xgo-plugin-sdk => $ROOT
EOF

    go get github.com/Inflowenger/go-plugin-sdk@latest
    go get github.com/Inflowenger/go-plugin-sdk/sdkv1@latest
    go get github.com/inflowenger/xgo-plugin-sdk@v0.0.0
  )

  # XGo refuses replace targets outside the workspace — join via go.work.
  if [[ ! -f "$ROOT/go.work" ]]; then
    log "creating go.work"
    (cd "$ROOT" && go work init . "$rel_from_root")
  else
    log "adding $rel_from_root to go.work"
    (cd "$ROOT" && go work use "$rel_from_root")
  fi

  run_hint="cd \"$OUT\" && xgo run ."
else
  run_hint="xgo run ./$rel_from_root"
fi

cat <<EOF

$(ok "Plugin scaffolded at $OUT")

  main.xgo              event-style handlers (edit me)
  .env.inflow           fill PLUGIN_ID / INFRA_CRED / INFRA_URL
  .env.inflow.example   template for teammates

Run (from repo root unless standalone):
  # edit $OUT/.env.inflow first
  $run_hint

Tips:
  - Every handler must end with job.done / job.doneWithError exactly once
  - p.start() returns immediately — keep select {} at the bottom
  - Forms / middleware / context cmds stay on sdkv1 — import and call through

EOF
