# create-pi-workspace

`create-pi-workspace` creates safe multi-worktree development workspaces for **Prime Agent**, **Pi/Honcho**, or both.

## Generated layout

```text
my-project/
├── my-project-main/        # canonical checkout on the default branch
├── my-project-1/           # stable parallel slot (branch name may differ)
├── my-project-2/
├── ressources/             # shared, non-Git files; never copied or removed
├── AGENTS.md               # instructions inherited by every worktree
├── .agent-workspace.json   # explicit workspace contract
└── my-project.code-workspace
```

Git worktree metadata is authoritative for live worktrees and slot allocation. The manifest records the layout and selected agent integration; the VS Code file is synchronized editor metadata.

## Requirements

- Zsh 5+, including `zsh/system`
- Git 2.28+
- Node.js 18+
- For new GitHub repositories: authenticated `gh` and `fzf`
- Optional: Prime Agent and/or Pi with Honcho

## Install

```sh
./install.sh install
./install.sh update
./install.sh remove
```

The destination defaults to `${XDG_BIN_HOME:-$HOME/.local/bin}` and can be overridden with `BINDIR`.

## Usage

```text
create-pi-workspace <repo-name> [--repo-url <git-url>] [--org <organization>]
                                    [--visibility private|public]
                                    [--agent pi|prime-agent|both]
                                    [--apply-merge-policy|--no-merge-policy]
create-pi-workspace add-worktree [branch]
create-pi-workspace remove-worktree <number|name>
```

The default agent mode is `both`:

- `pi` registers only Git worktrees in `~/.honcho/config.json`.
- `prime-agent` creates project context but does not use Honcho. Start Prime Agent inside the desired worktree; its session picker scopes sessions by working directory.
- `both` enables both behaviors.

Prime Agent does not have a shared project-memory registry. Durable cross-session memories remain an explicit Prime Agent operation; the CLI never silently changes global memory.

### Create or clone

```sh
create-pi-workspace my-project --agent prime-agent
create-pi-workspace my-project --org my-org --visibility private
create-pi-workspace my-project git@github.com:owner/repository.git
```

New repositories are private by default and apply the documented GitHub merge policy unless `--no-merge-policy` is used. Cloned repositories are not changed unless `--apply-merge-policy` is supplied.

### Add and remove worktrees

Run commands from the workspace container, any worktree, or `ressources/`:

```sh
create-pi-workspace add-worktree
create-pi-workspace add-worktree feat/billing
create-pi-workspace remove-worktree 2
```

`add-worktree` allocates the lowest unused numbered slot. Without a branch argument it creates a slot-named branch; with a branch argument it checks out an existing local branch or creates it from the default branch. Slot identity and branch identity are independent.

`remove-worktree` refuses dirty, untracked, detached, or unregistered worktrees. It removes editor/Honcho metadata as applicable but retains the actual branch. It never mutates `ressources/`.

## Workspace safety contract

The generated parent `AGENTS.md` tells supported agents to:

- treat sibling worktrees as user-owned and potentially active;
- scope services, ports, containers, queues, locks, test data, and cleanup to the current worktree;
- ask before destructive cleanup or cross-worktree testing;
- preserve the shared `ressources/` directory.

## Safety and concurrency

Workspace and Honcho updates are locked and written atomically. Creation, add, and removal operations use rollback on ordinary errors and `HUP`, `INT`, or `TERM`. Git worktree metadata—not directory globs or the VS Code file—determines whether a slot is registered.

This release intentionally does not support legacy `<project>-0` workspaces; create or migrate them explicitly to the `<project>-main` contract.

## Development

```sh
zsh -n create-pi-workspace
zsh tests/run.zsh
zsh tests/install.zsh
```
