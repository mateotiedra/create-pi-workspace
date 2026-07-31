#!/usr/bin/env zsh
emulate -L zsh
setopt err_exit pipe_fail no_unset

root="${0:A:h:h}"
command="$root/create-pi-workspace"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

assert_contains() {
  [[ "$1" == *"$2"* ]] || { print -u2 "expected output to contain: $2"; exit 1; }
}

zsh -n "$command"
help="$($command --help 2>&1)"
assert_contains "$help" '--org <organization>'
if $command sample --org acme --repo-url https://example.test/repo.git >/dev/null 2>&1; then
  print -u2 '--org with --repo-url unexpectedly succeeded'
  exit 1
fi

mkdir -p "$tmp/bin" "$tmp/home"
log="$tmp/gh.log"
cat > "$tmp/bin/gh" <<'GH'
#!/bin/sh
set -eu
: "${GH_LOG:?}"
case "$1" in
  auth) [ "$2" = status ] ;;
  api)
    shift
    case "$1" in
      user) printf '%s\n' mateotiedra ;;
      --paginate) printf '%s\n' acme beta ;;
      --method) printf 'api %s\n' "$*" >> "$GH_LOG" ;;
      repos/*) printf '%s\n' '{"allow_squash_merge":true,"allow_merge_commit":false,"allow_rebase_merge":false,"delete_branch_on_merge":true}' ;;
      *) printf 'unexpected gh api: %s\n' "$*" >&2; exit 1 ;;
    esac ;;
  repo)
    shift
    printf 'repo %s\n' "$*" >> "$GH_LOG" ;;
  *) printf 'unexpected gh invocation: %s\n' "$*" >&2; exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"

cat > "$tmp/bin/fzf" <<'FZF'
#!/bin/sh
set -eu
input=$(cat)
: "${FZF_CALLS:?}"
call=1
[ -f "$FZF_CALLS" ] && call=$(($(cat "$FZF_CALLS") + 1))
printf '%s' "$call" > "$FZF_CALLS"
if [ -n "${FZF_RESULTS:-}" ] && [ -s "$FZF_RESULTS" ]; then
  result=$(sed -n "${call}p" "$FZF_RESULTS")
  [ "$result" = '__cancel__' ] && exit 130
  printf '%s\n' "$result"
else
  printf '%s\n' "$input" | sed -n '1p'
fi
FZF
chmod +x "$tmp/bin/fzf"

run_fresh() {
  local directory="$1" name="$2" results="$3"
  mkdir -p "$directory"
  local calls="$directory/fzf-calls"
  (cd "$directory" && HOME="$tmp/home" GH_LOG="$log" FZF_CALLS="$calls" FZF_RESULTS="$results" PATH="$tmp/bin:$PATH" "$command" "$name")
}

run_fresh "$tmp/default" alpha ''
grep -F 'repo create mateotiedra/alpha --public --source=alpha-0 --remote=origin --push' "$log" >/dev/null
grep -F 'api --method PATCH repos/mateotiedra/alpha -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true' "$log" >/dev/null
[[ -d "$tmp/default/alpha/alpha-1" && -d "$tmp/default/alpha/alpha-2" ]]

: > "$log"
printf '%s\n' acme private > "$tmp/selected-results"
run_fresh "$tmp/selected" beta "$tmp/selected-results"
grep -F 'repo create acme/beta --private --source=beta-0 --remote=origin --push' "$log" >/dev/null

: > "$log"
printf '%s\n' private > "$tmp/org-results"
mkdir "$tmp/org"
(cd "$tmp/org" && HOME="$tmp/home" GH_LOG="$log" FZF_CALLS="$tmp/org/fzf-calls" FZF_RESULTS="$tmp/org-results" PATH="$tmp/bin:$PATH" "$command" delta --org beta)
grep -F 'repo create beta/delta --private --source=delta-0 --remote=origin --push' "$log" >/dev/null

printf '%s\n' __cancel__ > "$tmp/cancel-results"
mkdir "$tmp/cancel"
if (cd "$tmp/cancel" && HOME="$tmp/home" GH_LOG="$log" FZF_CALLS="$tmp/cancel/fzf-calls" FZF_RESULTS="$tmp/cancel-results" PATH="$tmp/bin:$PATH" "$command" cancelled) >/dev/null 2>&1; then
  print -u2 'cancelled selection unexpectedly succeeded'
  exit 1
fi
[[ ! -e "$tmp/cancel/cancelled" ]]

mkdir "$tmp/source"
(
  cd "$tmp/source"
  git init --initial-branch=main --quiet
  git -c user.name=test -c user.email=test@example.test commit --allow-empty --quiet -m initial
)
mkdir "$tmp/clone"
clone_output="$(cd "$tmp/clone" && HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" gamma "$tmp/source")"
assert_contains "$clone_output" 'Non-GitHub clone; skipping GitHub repository settings.'

[[ -L /home/daap/.local/bin/create-pi-workspace ]]
[[ "$(readlink /home/daap/.local/bin/create-pi-workspace)" == "$root/create-pi-workspace" ]]
print -- 'all tests passed'
