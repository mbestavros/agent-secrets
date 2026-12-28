# Decisions

Status: current. Read when: you change a rule or a limit, or you propose
an idea (check Not planned first).

These decisions are in force. The first entries come from the code and
the history at commit `78046c0`. Mark did not restate them on 2026-12-28.

## Form

- 2026-11-28: One POSIX `sh` script, with no dependencies other than the
  backend tools. It must pass on `sh` and `dash`, and pass ShellCheck.
  2026-12-28 review agrees: keep it a script
  ([review](reviews/2026-12-28-full-review.md#verdict)).
- 2026-11-28: `install.sh` copies the script to `~/.local/bin`. It does
  not make a symlink. To update, run `./install.sh` again.

## Security

- 2026-11-28: There is no command that prints a value. `run` is the only
  way to read one, and it sets environment variables for one command.
- 2026-11-28: Values never go in command-line arguments. The keychain
  backend sends its command on stdin to `security -i`.
- 2026-11-28: Helper tools run only from `/usr/bin:/bin:/usr/sbin:/sbin`.
  COMMAND gets the caller's `PATH`.
- 2026-11-28: `run` exports variables only after all lookups. A NAME can
  be the same as an internal variable.
- 2026-11-28: The `file` backend stores plain text, so it is never the
  default. It refuses files and directories that other users can read.
- 2026-11-28: Errors that only the user can fix tell agents to stop and
  ask, and not to ask for values or passwords.

## Values and names

- 2026-11-28: A NAME is a valid environment variable name, checked with an
  explicit character list (not ranges, which depend on locale).
- 2026-11-28: A value is one line of printable ASCII. The reason:
  `security find-generic-password -w` prints other values as hex.
- 2026-11-28: The keychain backend limit is about 3,900 characters,
  because `security -i` reads lines of 4,096 bytes maximum.

## Not planned

| Idea | Reason | Date |
|---|---|---|
| A `get` command that prints a value | An agent could read the value with no approval. | 2026-11-28 |
| Make `file` the default on Linux | It stores plain text. | 2026-11-28 |
