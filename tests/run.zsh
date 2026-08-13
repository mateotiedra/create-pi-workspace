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
[[ "$($command --version)" == 'create-pi-workspace 0.2.0' ]]
assert_contains "$help" '--org <organization>'
assert_contains "$help" '--visibility private|public'
assert_contains "$help" '--apply-merge-policy|--no-merge-policy'
assert_contains "$help" '--agent pi|prime-agent|both'
assert_contains "$help" 'create-pi-workspace add-worktree'
assert_contains "$help" 'create-pi-workspace remove-worktree <number|name>'
if $command sample --org acme --repo-url https://example.test/repo.git >/dev/null 2>&1; then
  print -u2 '--org with --repo-url unexpectedly succeeded'
  exit 1
fi

mkdir -p "$tmp/bin" "$tmp/home"
if (cd "$tmp" && HOME="$tmp/home" "$command" .hidden --repo-url https://example.test/repo.git) >/dev/null 2>&1; then
  print -u2 'repo name producing an invalid Git branch unexpectedly succeeded'
  exit 1
fi
[[ ! -e "$tmp/.hidden" ]]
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
      --method)
        printf 'api %s\n' "$*" >> "$GH_LOG"
        [ "${GH_FAIL_PATCH:-0}" = 0 ] || exit 42 ;;
      repos/*) printf '%s\n' '{"allow_squash_merge":true,"allow_merge_commit":false,"allow_rebase_merge":false,"delete_branch_on_merge":true}' ;;
      *) printf 'unexpected gh api: %s\n' "$*" >&2; exit 1 ;;
    esac ;;
  repo)
    shift
    case "$1" in
      create)
        printf 'repo %s\n' "$*" >> "$GH_LOG"
        [ "${GH_FAIL_CREATE:-0}" = 0 ] || exit 42 ;;
      delete) printf 'repo %s\n' "$*" >> "$GH_LOG" ;;
      view) printf '%s\n' "$2" ;;
      *) printf 'unexpected gh repo: %s\n' "$*" >&2; exit 1 ;;
    esac ;;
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
  shift 3
  mkdir -p "$directory"
  local calls="$directory/fzf-calls"
  (cd "$directory" && HOME="$tmp/home" GH_LOG="$log" FZF_CALLS="$calls" FZF_RESULTS="$results" PATH="$tmp/bin:$PATH" "$command" "$name" "$@")
}

run_fresh "$tmp/default" alpha ''
grep -F 'repo create mateotiedra/alpha --private --source=alpha-main --remote=origin --push' "$log" >/dev/null
grep -F 'api --method PATCH repos/mateotiedra/alpha -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true' "$log" >/dev/null
[[ -d "$tmp/default/alpha/alpha-1" && -d "$tmp/default/alpha/alpha-2" ]]
[[ -d "$tmp/default/alpha/ressources" ]]
[[ -f "$tmp/default/alpha/.agent-workspace.json" && -f "$tmp/default/alpha/AGENTS.md" ]]
node - "$tmp/default/alpha/.agent-workspace.json" "$tmp/default/alpha/alpha.code-workspace" <<'NODE'
const fs = require("node:fs");
const [manifestPath, workspacePath] = process.argv.slice(2);
const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
if (manifest.schemaVersion !== 1 || manifest.project !== "alpha" || manifest.primary !== "alpha-main" ||
    manifest.ressources !== "ressources" || manifest.agent !== "both") throw new Error("invalid workspace manifest");
const workspace = JSON.parse(fs.readFileSync(workspacePath, "utf8"));
for (const path of ["alpha-main", "alpha-1", "alpha-2", "ressources"]) {
  if (!workspace.folders.some((folder) => folder.path === path)) throw new Error(`${path} missing from workspace`);
}
NODE

node - "$tmp/home/.honcho/config.json" "$tmp/default/alpha/alpha-3" <<'NODE'
const fs = require("node:fs");
const [path, worktree] = process.argv.slice(2);
const config = JSON.parse(fs.readFileSync(path, "utf8"));
config.sessions[worktree] = "alpha";
fs.writeFileSync(path, `${JSON.stringify(config, null, 2)}
`);
NODE
if (
  cd "$tmp/default/alpha"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" add-worktree
) >/dev/null 2>&1; then
  print -u2 'add-worktree unexpectedly overwrote a stale Honcho mapping'
  exit 1
fi
grep -F "$tmp/default/alpha/alpha-3" "$tmp/home/.honcho/config.json" >/dev/null
node - "$tmp/home/.honcho/config.json" "$tmp/default/alpha/alpha-3" <<'NODE'
const fs = require("node:fs");
const [path, worktree] = process.argv.slice(2);
const config = JSON.parse(fs.readFileSync(path, "utf8"));
delete config.sessions[worktree];
fs.writeFileSync(path, `${JSON.stringify(config, null, 2)}
`);
NODE

: > "$log"
mkdir "$tmp/rollback"
if (
  cd "$tmp/rollback"
  HOME="$tmp/home" GH_LOG="$log" GH_FAIL_PATCH=1 FZF_CALLS="$tmp/rollback/fzf-calls" \
    FZF_RESULTS='' PATH="$tmp/bin:$PATH" "$command" rollback --org acme --visibility private
) >/dev/null 2>&1; then
  print -u2 'initial creation unexpectedly succeeded when GitHub policy update failed'
  exit 1
fi
[[ ! -e "$tmp/rollback/rollback" ]]
grep -F 'repo create acme/rollback --private --source=rollback-main --remote=origin --push' "$log" >/dev/null
grep -F 'repo delete acme/rollback --yes' "$log" >/dev/null
! grep -F "$tmp/rollback/rollback" "$tmp/home/.honcho/config.json" >/dev/null

: > "$log"
mkdir "$tmp/ambiguous"
if (
  cd "$tmp/ambiguous"
  HOME="$tmp/home" GH_LOG="$log" GH_FAIL_CREATE=1 FZF_CALLS="$tmp/ambiguous/fzf-calls" \
    FZF_RESULTS='' PATH="$tmp/bin:$PATH" "$command" ambiguous --org acme --visibility private
) >/dev/null 2>&1; then
  print -u2 'ambiguous GitHub creation unexpectedly succeeded'
  exit 1
fi
[[ ! -e "$tmp/ambiguous/ambiguous" ]]
grep -F 'repo delete acme/ambiguous --yes' "$log" >/dev/null

(
  cd "$tmp/default/alpha"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" add-worktree >/dev/null
)
[[ -d "$tmp/default/alpha/alpha-3" ]]
git -C "$tmp/default/alpha/alpha-main" show-ref --verify --quiet refs/heads/alpha-3
node - "$tmp/default/alpha/alpha.code-workspace" "$tmp/home/.honcho/config.json" "$tmp/default/alpha/alpha-3" <<'NODE'
const fs = require("node:fs");
const [workspacePath, honchoPath, worktreePath] = process.argv.slice(2);
const workspace = JSON.parse(fs.readFileSync(workspacePath, "utf8"));
if (!workspace.folders.some((folder) => folder.path === "alpha-3")) throw new Error("alpha-3 missing from VS Code workspace");
const honcho = JSON.parse(fs.readFileSync(honchoPath, "utf8"));
if (honcho.sessions[worktreePath] !== "alpha") throw new Error("alpha-3 missing from Honcho project");
NODE

(
  cd "$tmp/default/alpha/alpha-1"
  git -c commit.gpgsign=false -c user.name=test -c user.email=test@example.test commit --allow-empty --quiet -m 'worktree-only commit'
  mkdir -p nested/directory
  cd nested/directory
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" add-worktree >/dev/null
)
[[ -d "$tmp/default/alpha/alpha-4" ]]
[[ "$(git -C "$tmp/default/alpha/alpha-main" rev-parse alpha-4)" == "$(git -C "$tmp/default/alpha/alpha-main" rev-parse main)" ]]
[[ "$(git -C "$tmp/default/alpha/alpha-main" rev-parse alpha-4)" != "$(git -C "$tmp/default/alpha/alpha-main" rev-parse alpha-1)" ]]

mkdir "$tmp/fail-bin"
real_node="$(command -v node)"
cat > "$tmp/fail-bin/node" <<'NODE_FAIL'
#!/bin/sh
set -eu
: "${NODE_REAL:?}"
if [ "${1:-}" = - ] && [ "${2:-}" = "${NODE_FAIL_ACTION:-}" ]; then exit 42; fi
if [ "${1:-}" = - ] && [ "${2:-}" = register ] && [ -n "${NODE_SIGNAL_READY:-}" ]; then
  "$NODE_REAL" "$@"
  result=$?
  : > "$NODE_SIGNAL_READY"
  sleep 1
  exit "$result"
fi
exec "$NODE_REAL" "$@"
NODE_FAIL
chmod +x "$tmp/fail-bin/node"
if (
  cd "$tmp/default/alpha"
  HOME="$tmp/home" NODE_REAL="$real_node" NODE_FAIL_ACTION=register PATH="$tmp/fail-bin:$tmp/bin:$PATH" "$command" add-worktree
) >/dev/null 2>&1; then
  print -u2 'add-worktree unexpectedly succeeded when Honcho update failed'
  exit 1
fi

[[ ! -e "$tmp/default/alpha/alpha-5" ]]
! git -C "$tmp/default/alpha/alpha-main" show-ref --verify --quiet refs/heads/alpha-5
! grep -F '"path": "alpha-5"' "$tmp/default/alpha/alpha.code-workspace" >/dev/null
! grep -F "$tmp/default/alpha/alpha-5" "$tmp/home/.honcho/config.json" >/dev/null

mkdir -p "$tmp/default/alpha/alpha-main/.git/hooks"
cat > "$tmp/default/alpha/alpha-main/.git/hooks/post-checkout" <<'HOOK'
#!/bin/sh
exit 42
HOOK
chmod +x "$tmp/default/alpha/alpha-main/.git/hooks/post-checkout"
if (
  cd "$tmp/default/alpha"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" add-worktree
) >/dev/null 2>&1; then
  print -u2 'add-worktree unexpectedly succeeded when post-checkout failed'
  exit 1
fi
rm "$tmp/default/alpha/alpha-main/.git/hooks/post-checkout"
[[ ! -e "$tmp/default/alpha/alpha-5" ]]
! git -C "$tmp/default/alpha/alpha-main" show-ref --verify --quiet refs/heads/alpha-5
! grep -F '"path": "alpha-5"' "$tmp/default/alpha/alpha.code-workspace" >/dev/null
! grep -F "$tmp/default/alpha/alpha-5" "$tmp/home/.honcho/config.json" >/dev/null

(
  cd "$tmp/default/alpha"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" add-worktree >/dev/null
) &
first_add=$!
(
  cd "$tmp/default/alpha"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" add-worktree >/dev/null
) &
second_add=$!
wait "$first_add"
wait "$second_add"
[[ -d "$tmp/default/alpha/alpha-5" && -d "$tmp/default/alpha/alpha-6" ]]
node - "$tmp/default/alpha/alpha.code-workspace" "$tmp/home/.honcho/config.json" \
  "$tmp/default/alpha/alpha-5" "$tmp/default/alpha/alpha-6" <<'NODE'
const fs = require("node:fs");
const [workspacePath, honchoPath, ...worktrees] = process.argv.slice(2);
const workspace = JSON.parse(fs.readFileSync(workspacePath, "utf8"));
const honcho = JSON.parse(fs.readFileSync(honchoPath, "utf8"));
for (const worktree of worktrees) {
  const name = worktree.split("/").pop();
  if (!workspace.folders.some((folder) => folder.path === name)) throw new Error(`${name} missing from VS Code workspace`);
  if (honcho.sessions[worktree] !== "alpha") throw new Error(`${name} missing from Honcho project`);
}
NODE

signal_ready="$tmp/signal-ready"
(
  cd "$tmp/default/alpha"
  exec env HOME="$tmp/home" NODE_REAL="$real_node" NODE_SIGNAL_READY="$signal_ready" \
    PATH="$tmp/fail-bin:$tmp/bin:$PATH" "$command" add-worktree
) >/dev/null 2>&1 &
signal_pid=$!
for attempt in {1..100}; do
  [[ -e "$signal_ready" ]] && break
  sleep 0.02
done
[[ -e "$signal_ready" ]] || { print -u2 'timed out waiting for signal test'; exit 1; }
kill -TERM "$signal_pid"
if wait "$signal_pid"; then
  print -u2 'signalled add-worktree unexpectedly succeeded'
  exit 1
fi
[[ ! -e "$tmp/default/alpha/alpha-7" ]]
! git -C "$tmp/default/alpha/alpha-main" show-ref --verify --quiet refs/heads/alpha-7
! grep -F '"path": "alpha-7"' "$tmp/default/alpha/alpha.code-workspace" >/dev/null
! grep -F "$tmp/default/alpha/alpha-7" "$tmp/home/.honcho/config.json" >/dev/null

(
  cd "$tmp/default/alpha/alpha-1"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" remove-worktree 6 >/dev/null
)
[[ ! -e "$tmp/default/alpha/alpha-6" ]]
git -C "$tmp/default/alpha/alpha-main" show-ref --verify --quiet refs/heads/alpha-6
! grep -F '"path": "alpha-6"' "$tmp/default/alpha/alpha.code-workspace" >/dev/null
! grep -F "$tmp/default/alpha/alpha-6" "$tmp/home/.honcho/config.json" >/dev/null

touch "$tmp/default/alpha/alpha-5/untracked"
if (
  cd "$tmp/default/alpha"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" remove-worktree alpha-5
) >/dev/null 2>&1; then
  print -u2 'remove-worktree unexpectedly removed a dirty worktree'
  exit 1
fi
[[ -d "$tmp/default/alpha/alpha-5" ]]
grep -F '"path": "alpha-5"' "$tmp/default/alpha/alpha.code-workspace" >/dev/null
grep -F "$tmp/default/alpha/alpha-5" "$tmp/home/.honcho/config.json" >/dev/null
rm "$tmp/default/alpha/alpha-5/untracked"
if (
  cd "$tmp/default/alpha"
  HOME="$tmp/home" NODE_REAL="$real_node" NODE_FAIL_ACTION=unregister \
    PATH="$tmp/fail-bin:$tmp/bin:$PATH" "$command" remove-worktree 5
) >/dev/null 2>&1; then
  print -u2 'remove-worktree unexpectedly succeeded when Honcho update failed'
  exit 1
fi
[[ -d "$tmp/default/alpha/alpha-5" ]]
grep -F '"path": "alpha-5"' "$tmp/default/alpha/alpha.code-workspace" >/dev/null
grep -F "$tmp/default/alpha/alpha-5" "$tmp/home/.honcho/config.json" >/dev/null

mkdir "$tmp/pi-only"
(
  cd "$tmp/pi-only"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" pialpha "$tmp/default/alpha/alpha-main" --agent pi >/dev/null
)
[[ -d "$tmp/pi-only/pialpha/pialpha-main" ]]
! grep -F 'Prime Agent' "$tmp/pi-only/pialpha/AGENTS.md" >/dev/null

: > "$log"
printf '%s\n' acme > "$tmp/selected-results"
run_fresh "$tmp/selected" beta "$tmp/selected-results" --visibility public
grep -F 'repo create acme/beta --public --source=beta-main --remote=origin --push' "$log" >/dev/null

: > "$log"
printf '%s\n' private > "$tmp/org-results"
mkdir "$tmp/org"
(cd "$tmp/org" && HOME="$tmp/home" GH_LOG="$log" FZF_CALLS="$tmp/org/fzf-calls" FZF_RESULTS="$tmp/org-results" PATH="$tmp/bin:$PATH" "$command" delta --org beta)
grep -F 'repo create beta/delta --private --source=delta-main --remote=origin --push' "$log" >/dev/null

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
  git init --initial-branch=develop --quiet
  git -c user.name=test -c user.email=test@example.test commit --allow-empty --quiet -m initial
  git switch --quiet -c main
  git -c user.name=test -c user.email=test@example.test commit --allow-empty --quiet -m 'main-only commit'
  git switch --quiet develop
)
mkdir "$tmp/prime-only"
(
  cd "$tmp/prime-only"
  HOME="$tmp/prime-home" PATH="$tmp/bin:$PATH" "$command" prime "$tmp/source" --agent prime-agent >/dev/null
)
[[ -d "$tmp/prime-only/prime/prime-main" && -d "$tmp/prime-only/prime/ressources" ]]
[[ ! -e "$tmp/prime-home/.honcho/config.json" ]]
print -r -- 'shared reference' > "$tmp/prime-only/prime/ressources/keep.txt"
(
  cd "$tmp/prime-only/prime/ressources"
  HOME="$tmp/prime-home" PATH="$tmp/bin:$PATH" "$command" add-worktree feat/example >/dev/null
)
[[ "$(git -C "$tmp/prime-only/prime/prime-3" branch --show-current)" == feat/example ]]
(
  cd "$tmp/prime-only/prime/prime-main"
  HOME="$tmp/prime-home" PATH="$tmp/bin:$PATH" "$command" remove-worktree 3 >/dev/null
)
[[ ! -d "$tmp/prime-only/prime/prime-3" ]]
git -C "$tmp/prime-only/prime/prime-main" show-ref --verify --quiet refs/heads/feat/example
[[ "$(cat "$tmp/prime-only/prime/ressources/keep.txt")" == 'shared reference' ]]
[[ ! -e "$tmp/prime-home/.honcho/config.json" ]]

git config -f "$tmp/gitconfig" url."file://$tmp/source".insteadOf https://github.com/acme/source.git
mkdir "$tmp/github-clone-default" "$tmp/github-clone-opt-in"
: > "$log"
github_default_output="$(
  cd "$tmp/github-clone-default"
  HOME="$tmp/home" GH_LOG="$log" GIT_CONFIG_GLOBAL="$tmp/gitconfig" PATH="$tmp/bin:$PATH" \
    "$command" epsilon https://github.com/acme/source.git
)"
assert_contains "$github_default_output" 'Existing repository settings unchanged.'
[[ ! -s "$log" ]]
(
  cd "$tmp/github-clone-opt-in"
  HOME="$tmp/home" GH_LOG="$log" GIT_CONFIG_GLOBAL="$tmp/gitconfig" PATH="$tmp/bin:$PATH" \
    "$command" zeta https://github.com/acme/source.git --apply-merge-policy >/dev/null
)
grep -F 'api --method PATCH repos/acme/source -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true' "$log" >/dev/null

mkdir "$tmp/clone"
: > "$log"
clone_output="$(cd "$tmp/clone" && HOME="$tmp/home" GH_LOG="$log" PATH="$tmp/bin:$PATH" "$command" gamma "$tmp/source")"
[[ ! -s "$log" ]]
assert_contains "$clone_output" 'Existing repository settings unchanged.'
(
  cd "$tmp/clone/gamma/gamma-2"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" add-worktree >/dev/null
)
[[ "$(git -C "$tmp/clone/gamma/gamma-main" rev-parse gamma-3)" == "$(git -C "$tmp/clone/gamma/gamma-main" rev-parse develop)" ]]
[[ "$(git -C "$tmp/clone/gamma/gamma-main" rev-parse gamma-3)" != "$(git -C "$tmp/clone/gamma/gamma-main" rev-parse origin/main)" ]]

mkdir "$tmp/parallel-a" "$tmp/parallel-b"
(
  cd "$tmp/parallel-a"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" one "$tmp/source" >/dev/null
) &
parallel_a=$!
(
  cd "$tmp/parallel-b"
  HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$command" two "$tmp/source" >/dev/null
) &
parallel_b=$!
wait "$parallel_a"
wait "$parallel_b"
node - "$tmp/home/.honcho/config.json" "$tmp/parallel-a/one" "$tmp/parallel-b/two" <<'NODE'
const fs = require("node:fs");
const [configPath, oneRoot, twoRoot] = process.argv.slice(2);
const config = JSON.parse(fs.readFileSync(configPath, "utf8"));
for (const [root, project] of [[oneRoot, "one"], [twoRoot, "two"]]) {
  for (const suffix of ["main", "1", "2"]) {
    const worktree = `${root}/${project}-${suffix}`;
    if (config.sessions[worktree] !== project) throw new Error(`missing concurrent registration: ${worktree}`);
  }
}
NODE

[[ -x "$command" ]]
print -- 'all tests passed'
