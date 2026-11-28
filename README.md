# agent-secrets

Store API keys in your operating system's secret store, and give them only to the commands that need them.

Programs read keys from environment variables. `agent-secrets run` sets those variables for one command. Keys are not kept in project files or shell profiles, so an AI coding agent that reads your files or environment does not see them by accident.

```sh
agent-secrets set OPENAI_API_KEY
agent-secrets run OPENAI_API_KEY -- npm test
```

## Install

1. Clone the repository.
2. Run the install script:

   ```sh
   ./install.sh
   ```

   The script copies `agent-secrets` to `~/.local/bin`. To use a different directory, set `BIN_DIR`.

3. On a Linux desktop, you can use Secret Service instead of files:

   ```sh
   ./install.sh --backend secret-service
   ```

4. Make sure `~/.local/bin` is in your `PATH`.

To update, pull the repository and run `./install.sh` again.

## Commands

| Command | Description |
|---|---|
| `agent-secrets set NAME` | Store a value for NAME. The value is read with hidden input. |
| `agent-secrets run NAME[,NAME...] -- COMMAND [ARG...]` | Run COMMAND with each NAME set as an environment variable. |
| `agent-secrets list` | Show the stored names. Values are never shown. |
| `agent-secrets delete NAME` | Remove the value for NAME. |
| `agent-secrets backend [NAME]` | Show the backend in use, or select backend NAME. |

A NAME is a valid environment variable name: letters, digits, and underscores, not starting with a digit.

`run` replaces itself with COMMAND, so COMMAND gets the same exit status, signals, and terminal. Values are not put in command-line arguments, where other processes can see them.

## Backends

| Backend | Where values are stored | Default on |
|---|---|---|
| `keychain` | The macOS login Keychain, with the `security` tool | macOS |
| `secret-service` | GNOME Keyring or KWallet, with `secret-tool` | |
| `file` | One file for each value in `~/.local/share/agent-secrets/secrets`, readable only by you | Linux and other systems |

The backend is selected in this order:

1. The `AGENT_SECRETS_BACKEND` environment variable.
2. The file `~/.config/agent-secrets/backend`, which `agent-secrets backend NAME` and `./install.sh --backend NAME` write.
3. The default for the operating system.

Values are not moved when you change the backend. Set them again.

On a Linux server, use the `file` backend. Secret Service usually needs a desktop login session.

### macOS notes

- `set` uses the prompt from `security`, which asks for the value two times. It needs a terminal.
- Keychain items are stored with the service name `agent-secrets` and the account name NAME.
- Over SSH, the login Keychain is usually not available. Run `security unlock-keychain` in the SSH session first, or run `set` in Terminal on the Mac.
- launchd jobs in your login session can read the Keychain, also when the screen is locked.
- Store values only with `agent-secrets set`. If an item with service `agent-secrets` was made in another app, such as Keychain Access, macOS can show an access dialog. A scheduled job then waits until someone answers it. To fix this, delete the item and store it again with `agent-secrets set`.

## Scheduled jobs

Put `agent-secrets run` in front of the command in the job. Use the absolute path, because launchd and systemd do not use your shell's `PATH`.

launchd `ProgramArguments`:

```xml
<array>
    <string>/Users/you/.local/bin/agent-secrets</string>
    <string>run</string>
    <string>MY_API_KEY</string>
    <string>--</string>
    <string>/path/to/program</string>
</array>
```

systemd service:

```ini
ExecStart=%h/.local/bin/agent-secrets run MY_API_KEY -- /path/to/program
```

## Use with AI coding agents

- Tell the agent to use `agent-secrets list` to see the available names, and `agent-secrets run` to start commands that need keys.
- Do not run `agent-secrets set` through the agent. Run it in your own terminal.
- When only the user can fix a problem, such as a locked Keychain or a missing value, the error message gives the command to run. It also tells agents to stop and ask the user, and not to ask for secret values or passwords.
- Do not put keys in project files, `.env` files, or shell profiles.

You can also deny the commands that print values. For Claude Code, add rules like these to `.claude/settings.json` or `~/.claude/settings.json`:

```json
{
  "permissions": {
    "deny": [
      "Bash(security find-generic-password:*)",
      "Bash(secret-tool lookup:*)",
      "Read(~/.local/share/agent-secrets/**)"
    ]
  }
}
```

## Limits

agent-secrets prevents accidental disclosure. It is not a sandbox.

- Any process that runs as your user can read your values. For example, `agent-secrets run NAME -- printenv NAME` prints a value. Deny rules match command text, so they do not stop a determined process.
- COMMAND can print or log its environment. agent-secrets does not remove values from output.
- Values are single lines. A trailing newline is removed.

## Uninstall

1. Delete the values that you do not need with `agent-secrets delete NAME`.
2. Remove the command:

   ```sh
   ./install.sh --uninstall
   ```

## Development

The unit tests use stub versions of `security` and `secret-tool`. They do not change your real secret store.

```sh
sh tests/run-tests.sh
TEST_SHELL=dash dash tests/run-tests.sh
shellcheck -s sh -x agent-secrets install.sh tests/*.sh tests/stubs/*
```

The integration tests use the real secret store of the selected backend. They add and delete one value named `AGENT_SECRETS_TEST_<pid>`. For the keychain backend, they need `expect` and a Keychain that this session can use.

```sh
AGENT_SECRETS_BACKEND=file sh tests/integration.sh
```

CI runs the unit tests on Linux and macOS. It also runs the integration tests with a test keyring on Linux and a test keychain on macOS. If the output format or exit statuses of `security` or `secret-tool` change, the integration tests fail.
