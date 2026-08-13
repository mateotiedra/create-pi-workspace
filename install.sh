#!/bin/sh
set -eu

usage() {
  printf '%s\n' 'usage: ./install.sh install|update|remove' >&2
}

operation=${1:-}
[ "$#" -eq 1 ] || { usage; exit 2; }
case "$operation" in install|update|remove) ;; *) usage; exit 2 ;; esac

script_dir=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
source_file="$script_dir/create-pi-workspace"
bindir=${BINDIR:-${XDG_BIN_HOME:-$HOME/.local/bin}}
target="$bindir/create-pi-workspace"
marker="$bindir/.create-pi-workspace.managed"

digest_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    printf '%s\n' 'sha256sum or shasum is required' >&2
    return 1
  fi
}

is_legacy_link() {
  [ -L "$target" ] || return 1
  link=$(readlink "$target") || return 1
  case "$link" in
    /*) candidate=$link ;;
    *) candidate=$bindir/$link ;;
  esac
  candidate_dir=$(CDPATH= cd "$(dirname "$candidate")" 2>/dev/null && pwd -P) || return 1
  [ "$candidate_dir/$(basename "$candidate")" = "$source_file" ]
}

is_managed() {
  if is_legacy_link; then return 0; fi
  if [ -f "$marker" ] && [ -f "$target" ]; then
    expected=$(cat "$marker") || return 1
    actual=$(digest_file "$target") || return 1
    if [ "$expected" = "$actual" ]; then return 0; fi
    cmp -s "$source_file" "$target"
    return
  fi
  [ -f "$target" ] && cmp -s "$source_file" "$target"
}

case "$operation" in
  remove)
    if [ ! -e "$target" ] && [ ! -L "$target" ]; then
      rm -f "$marker"
      printf 'create-pi-workspace is not installed in %s\n' "$bindir"
      exit 0
    fi
    if ! is_managed; then
      printf 'refusing to remove unrelated command: %s\n' "$target" >&2
      exit 1
    fi
    rm -f "$target" "$marker"
    printf 'Removed %s\n' "$target"
    ;;
  install|update)
    [ -f "$source_file" ] || { printf 'source executable not found: %s\n' "$source_file" >&2; exit 1; }
    if [ "$operation" = update ] && ! is_managed; then
      printf 'no managed installation found at %s; run install first\n' "$target" >&2
      exit 1
    fi
    if { [ -e "$target" ] || [ -L "$target" ]; } && ! is_managed; then
      printf 'refusing to overwrite unrelated command: %s\n' "$target" >&2
      exit 1
    fi
    mkdir -p "$bindir"
    temporary="$bindir/.create-pi-workspace.$$"
    marker_temporary="$bindir/.create-pi-workspace.managed.$$"
    trap 'rm -f "$temporary" "$marker_temporary"' EXIT HUP INT TERM
    cp "$source_file" "$temporary"
    chmod 755 "$temporary"
    digest_file "$temporary" > "$marker_temporary"
    chmod 600 "$marker_temporary"
    mv -f "$temporary" "$target"
    mv -f "$marker_temporary" "$marker"
    trap - EXIT HUP INT TERM
    [ "$operation" = install ] && verb=Installed || verb=Updated
    printf '%s %s\n' "$verb" "$target"
    ;;
esac
