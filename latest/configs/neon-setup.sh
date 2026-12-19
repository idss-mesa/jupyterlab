#!/usr/bin/env bash
# neon-setup — switch the NEON tool server (neon-mcp) on for OpenCode.
#
# The image's opencode.json starts with four MCP servers (irods, mesa,
# formation, filesystem). This helper adds a fifth, "neon", to
#   ~/.config/opencode/opencode.json
# so an agent can search NEON data products, check availability and fetch
# citations (https://github.com/idss-mesa/neon-mcp). Those tools need no NEON
# account or token.
#
# It installs nothing unless asked: with neon-mcp missing it stops and says
# so; `neon-setup --install` installs it with pip first. `neon-setup --off`
# takes the entry out again. It edits only this ephemeral container home.
set -euo pipefail

CFG="${OPENCODE_CONFIG:-$HOME/.config/opencode/opencode.json}"
PKG="${NEON_MCP_SOURCE:-git+https://github.com/idss-mesa/neon-mcp}"

c_cyan=$'\e[38;2;45;212;191m'; c_orange=$'\e[38;2;212;113;42m'
c_muted=$'\e[38;2;74;98;114m'; c_off=$'\e[0m'
say()  { printf '%s%s%s\n' "$c_cyan" "$1" "$c_off"; }
warn() { printf '%s%s%s\n' "$c_orange" "$1" "$c_off" >&2; }
note() { printf '%s%s%s\n' "$c_muted" "$1" "$c_off"; }

usage() {
  cat <<USAGE
Usage: neon-setup [--install | --off | --status]

  (no option)  Add the "neon" MCP server to OpenCode's config.
  --install    Install neon-mcp with pip first if it is missing, then add it.
  --off        Remove the "neon" MCP server from OpenCode's config.
  --status     Say whether neon-mcp is installed and registered.
USAGE
}

mode="on"
case "${1:-}" in
  "") ;;
  --install) mode="install" ;;
  --off) mode="off" ;;
  --status) mode="status" ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac

# Edit the config with python3 (always in the image); never print its contents.
edit_config() {  # $1 = on|off|status, $2 = path to neon-mcp (for "on")
  python3 - "$CFG" "$1" "${2:-}" <<'PY'
import json, os, sys, tempfile

path, action, binary = sys.argv[1:4]
try:
    with open(path, encoding="utf-8") as fh:
        cfg = json.load(fh)
except FileNotFoundError:
    cfg = {"$schema": "https://opencode.ai/config.json"}
except json.JSONDecodeError as exc:
    sys.exit(f"{path} is not valid JSON ({exc}); not changed.")
if not isinstance(cfg, dict):
    sys.exit(f"{path} does not hold a JSON object; not changed.")
mcp = cfg.setdefault("mcp", {})
if not isinstance(mcp, dict):
    sys.exit(f'"mcp" in {path} is not an object; not changed.')

if action == "status":
    print("registered" if "neon" in mcp else "not registered")
    sys.exit(0)
if action == "on":
    mcp["neon"] = {"type": "local", "command": [binary, "--transport", "stdio"], "enabled": True}
else:
    if mcp.pop("neon", None) is None:
        sys.exit(0)

os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path) or ".", prefix=".opencode.", suffix=".json")
with os.fdopen(fd, "w", encoding="utf-8") as fh:
    json.dump(cfg, fh, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY
}

if [ "$mode" = "off" ]; then
  edit_config off
  say "NEON tool server removed from OpenCode."
  exit 0
fi

if [ "$mode" = "status" ]; then
  if command -v neon-mcp >/dev/null 2>&1; then note "neon-mcp: installed ($(command -v neon-mcp))"; else note "neon-mcp: not installed"; fi
  note "OpenCode: $(edit_config status)"
  exit 0
fi

if ! command -v neon-mcp >/dev/null 2>&1; then
  if [ "$mode" = "install" ]; then
    say "Installing neon-mcp ..."
    python3 -m pip install -q "$PKG"
    hash -r
  fi
  if ! command -v neon-mcp >/dev/null 2>&1; then
    warn "neon-mcp is not installed in this app."
    warn "Run: neon-setup --install"
    exit 1
  fi
fi

BIN="$(command -v neon-mcp)"
edit_config on "$BIN"
say "NEON tool server added to OpenCode."
if command -v opencode >/dev/null 2>&1; then
  opencode mcp list 2>/dev/null | grep -i neon || note "Run 'opencode mcp list' to see it."
fi
note "To take it out again: neon-setup --off"
