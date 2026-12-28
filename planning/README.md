# Planning

Development documents for agent-secrets, written for agents. The shared
rules are in the planning-workflow skill. This file lists the documents
and the local rules.

This is a small project. The repository [README](../README.md) describes
the commands, backends, and tests, so there is no `architecture.md`.
Start with [backlog.md](backlog.md).

## Core

| Document | Read when |
|---|---|
| [backlog.md](backlog.md) | Choosing or finishing work, or Mark asks what waits for him |
| [decisions.md](decisions.md) | Changing a rule or a limit; proposing an idea (check Not planned) |

## Proposals

Open proposals only.

| ID | Title | Status |
|---|---|---|

## Reviews

Open reviews only. Finding prefixes used so far: R (findings), I (ideas).

| Review | Topic |
|---|---|
| [2026-12-28-full-review.md](reviews/2026-12-28-full-review.md) | Full review of code, tests, CI, and README |

## Archive

| Folder | Read when |
|---|---|
| archive/ | Only when the task needs history or the reason for a decision. Not created yet. |

## Local rules

- Test commands are in the repository README, section Development.
- Run the unit tests with `sh` and with `dash` before each commit.
- Do not run `tests/integration.sh` with the keychain backend on Mark's
  Mac unless he asks. It writes to the real login Keychain.
