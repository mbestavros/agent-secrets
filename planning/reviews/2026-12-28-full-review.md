# Review: full review of agent-secrets (2026-12-28)

Status: open. Read when: you fix one of these findings, or you change
the backends, the `run` command, or the agent rules in the README.

Scope: all tracked files (`agent-secrets`, `install.sh`, `tests/`, CI,
README), at commit `78046c0`.

## Method

- Evidence labels: **Tested** (reproduced), **Measured** (live data or
  logs, read only), **Read** (found by reading only).
- Ran `sh tests/run-tests.sh` and `TEST_SHELL=dash dash tests/run-tests.sh`:
  42 tests, 0 failed, on each shell.
- Ran `tests/integration.sh` with the file backend in a scratch
  `XDG_DATA_HOME`: 6 tests, 0 failed.
- Reproduced edge cases with the test stubs in a scratch directory.
- Read the CI runs with `gh run list`: the last push run passed.
- Not checked: the integration tests against the real login Keychain
  (CI runs them against a test keychain). ShellCheck is not installed on
  this machine, so ShellCheck was not run locally. CI runs it.

## Verdict

The tool is complete and in good condition. The installed copy in
`~/.local/bin` is the same as `main`, and `main` is the same as
`origin/main`. The code handles the hard cases well: values never go in
argv, helper tools run only from system directories, NAMEs that match
internal variables are safe, and errors tell agents to stop and ask.

Keep it as one POSIX `sh` script. The findings below are small fixes.
The only change that would give much more security is a per-use approval
outside the agent (for example Touch ID). That needs a compiled helper and
is not worth it now (see I2).

## Status

| ID | Problem | Severity | Evidence | State |
|---|---|---|---|---|
| R1 | README says the `ask` rule prevents key theft, but other command forms skip the rule | Medium | Read | Fixed |
| R2 | `set` with a locked Secret Service gives no instruction to the user or agent | Low | Tested | Fixed |
| R3 | `kc_set` can fail with no message | Low | Read | Fixed |
| R4 | `file_check` does not see ACLs that give other users access | Low | Read | Open |

## Findings

### R1: The `ask` rule does not match all forms of `run`

The README says that the rule `Bash(agent-secrets run *)` prevents an
agent from sending a key to another server. The rule matches command
text. These forms do not start with `agent-secrets run`, so the rule may
not match them (not tested against Claude Code):

- `~/.local/bin/agent-secrets run NAME -- ...`
- `env agent-secrets run ...`, `sh -c 'agent-secrets run ...'`

The Claude Code permissions documentation confirms this
(https://code.claude.com/docs/en/permissions, read 2026-12-28):
`Bash(curl *)` does not stop `/usr/bin/curl ...` or
`sh -c 'curl ...'`. A `*` can be at the start of a rule.

The deny rules have the same gap. For example,
`echo 'find-generic-password -s agent-secrets -a NAME -w' | security -i`
and `/usr/bin/security find-generic-password ...` do not match
`Bash(security find-generic-password *)`.

The Limits section says that deny rules do not stop a determined process.
But the "Approve each command" section says "To prevent this", which is
stronger than the rules can give.

Fix:

1. Add rules for the absolute path and for `security -i`.
2. Change "To prevent this" to "To make this less likely".
3. Start each rule with `*`, so that it also matches absolute paths
   and `sh -c`. Say that a script or a variable still skips the rules.

### R2: Locked Secret Service on `set` gives a raw error

Reproduced with the stubs and `STUB_LOCKED=1`:

```
$ printf 'v\n' | agent-secrets set --stdin K
secret-tool: Cannot autolaunch D-Bus without X11 $DISPLAY
```

`run`, `list`, and `delete` call `ss_unavailable`, which gives the fix and
the "AI agents: stop" lines. `ss_set` does not. The keychain backend has
this message on `set` (`test_keychain_set_when_unavailable`).

Fix: in `ss_set`, call `ss_unavailable` and return 1 when `secret-tool
store` fails. Add `test_secret_service_set_when_unavailable`.

### R3: `kc_set` can fail with no message

`kc_set` reads the value back after `security -i`. If `security -i` exits
0 but did not store the item, `kc_get` returns 2 (not found), and
`kc_set` returns 1 with no message. The user sees only exit status 1.

It is not tested whether the real `security -i` exits 0 when its command
fails. If it does, this case is likely, for example when the user denies
a Keychain dialog.

Fix: when the read-back returns 2, call `die` with "the Keychain did not
store the value". Add a stub mode that makes `-i` store nothing.

### R4: `file_check` does not check ACLs

`file_check` reads the mode bits from `ls -ldn`. An ACL can give another
user read access while the mode bits are `------` for group and others.
`ls` then shows `+` after the mode. The file backend is never the default,
and the script makes the files, so this needs a user to add an ACL.

Fix: also reject a path when character 11 of the `ls -ldn` mode field is
`+`. On Linux, this needs a test with `setfacl`, which is optional in CI.

## Possible improvements

These are not defects. Do them only if a real need comes up.

| ID | Idea | Recommendation |
|---|---|---|
| I1 | `run STORED=ENV`: give a stored value to a different variable name, for example two `OPENAI_API_KEY` values for two accounts | Do it only when Mark needs two accounts. Small change in `cmd_run`. |
| I2 | Per-use approval outside the agent, such as Touch ID, with a Keychain access control | Not now. It needs a compiled Swift helper, signing, and a second install path. It also stops launchd jobs that run with no user present. |
| I3 | `--version`, or a check that the installed copy matches the repository | Not needed. `./install.sh` again is the update path, and it is fast. |
| I4 | Use an existing tool instead, such as `envchain` or `op run` (1Password CLI) | Not tested here. `envchain` has a similar design. This tool adds agent-specific error messages, the fixed helper PATH, and the README rules. Keep this tool. |

## Proposed order

1. R2 and R3: small code fixes with tests, in one commit each.
2. R1: README change only.
3. R4: optional. The file backend is not used on this Mac.

Mark chose R1, R2, and R3 on 2026-12-28. R4 is not scheduled.
