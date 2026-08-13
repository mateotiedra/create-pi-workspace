#!/usr/bin/env zsh
emulate -L zsh
setopt err_exit pipe_fail no_unset

root="${0:A:h:h}"
installer="$root/install.sh"
source_command="$root/create-pi-workspace"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
bindir="$tmp/bin"

BINDIR="$bindir" "$installer" install >/dev/null
[[ -x "$bindir/create-pi-workspace" && ! -L "$bindir/create-pi-workspace" ]]
cmp -s "$source_command" "$bindir/create-pi-workspace"
[[ -f "$bindir/.create-pi-workspace.managed" ]]

BINDIR="$bindir" "$installer" update >/dev/null
cmp -s "$source_command" "$bindir/create-pi-workspace"
print -- 'unrelated' > "$bindir/create-pi-workspace"
if BINDIR="$bindir" "$installer" update >/dev/null 2>&1; then
  print -u2 'installer unexpectedly overwrote a replacement behind a stale marker'
  exit 1
fi
if BINDIR="$bindir" "$installer" remove >/dev/null 2>&1; then
  print -u2 'installer unexpectedly removed a replacement behind a stale marker'
  exit 1
fi
[[ "$(<"$bindir/create-pi-workspace")" == unrelated ]]
cp "$source_command" "$bindir/create-pi-workspace"
chmod 755 "$bindir/create-pi-workspace"
BINDIR="$bindir" "$installer" remove >/dev/null
[[ ! -e "$bindir/create-pi-workspace" && ! -e "$bindir/.create-pi-workspace.managed" ]]

mkdir -p "$bindir"
print -- 'unrelated' > "$bindir/create-pi-workspace"
if BINDIR="$bindir" "$installer" install >/dev/null 2>&1; then
  print -u2 'installer unexpectedly overwrote an unrelated command'
  exit 1
fi
[[ "$(<"$bindir/create-pi-workspace")" == unrelated ]]
rm "$bindir/create-pi-workspace"

relative_source="$(node -e 'process.stdout.write(require("node:path").relative(process.argv[1], process.argv[2]))' "$bindir" "$source_command")"
ln -s "$relative_source" "$bindir/create-pi-workspace"
BINDIR="$bindir" "$installer" update >/dev/null
[[ -x "$bindir/create-pi-workspace" && ! -L "$bindir/create-pi-workspace" ]]
cmp -s "$source_command" "$bindir/create-pi-workspace"
BINDIR="$bindir" "$installer" remove >/dev/null

print -- 'installer tests passed'
