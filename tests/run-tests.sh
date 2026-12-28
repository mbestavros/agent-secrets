#!/bin/sh
# Run the agent-secrets tests. Set TEST_SHELL to test with another shell, for example dash.
# Commands in single quotes run in the child shell that agent-secrets starts.
# shellcheck disable=SC2016
set -u

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
test_shell=$(command -v "${TEST_SHELL:-sh}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base_path=$PATH

# shellcheck source=tests/lib.sh
. "$repo/tests/lib.sh"

# agent-secrets runs helper tools only from the directories in safe_path, not from PATH.
# The tests use copies of the script with other directories in safe_path.
mkdir -p "$tmp/empty"
sed "s|^safe_path=|safe_path=$tmp/stub/bin:|" "$repo/agent-secrets" > "$tmp/agent-secrets"
sed "s|^safe_path=.*|safe_path=$tmp/empty|" "$repo/agent-secrets" > "$tmp/agent-secrets-no-tools"

as() {
    "$test_shell" "$tmp/agent-secrets" "$@"
}

as_without_tools() {
    "$test_shell" "$tmp/agent-secrets-no-tools" "$@"
}

setup() {
    rm -rf "${tmp:?}/home" "${tmp:?}/stub"
    mkdir -p "$tmp/home" "$tmp/stub/bin" "$tmp/stub/store"
    export HOME="$tmp/home"
    export XDG_CONFIG_HOME="$HOME/config" XDG_DATA_HOME="$HOME/data"
    export AGENT_SECRETS_BACKEND=file
    export STUB_STORE="$tmp/stub/store"
    unset STUB_LOCKED
    PATH=$base_path
    cp "$repo/tests/stubs/security" "$repo/tests/stubs/secret-tool" "$tmp/stub/bin/"
    chmod +x "$tmp/stub/bin/"*
}

stub_linux() {
    printf '#!/bin/sh\necho Linux\n' > "$tmp/stub/bin/uname"
    chmod +x "$tmp/stub/bin/uname"
    unset AGENT_SECRETS_BACKEND
}

test_file_set_and_run() {
    printf 'a b$c"d\n' | as set --stdin API_KEY > /dev/null 2>&1 || fail "set failed"
    out=$(as run API_KEY -- sh -c 'printf %s "$API_KEY"')
    assert_eq "$out" 'a b$c"d'
}

test_file_value_is_owner_only() {
    printf 'v\n' | as set --stdin API_KEY > /dev/null 2>&1
    # shellcheck disable=SC2012
    perms=$(ls -l "$XDG_DATA_HOME/agent-secrets/secrets/API_KEY" | cut -c1-10)
    assert_eq "$perms" "-rw-------"
    # shellcheck disable=SC2012
    perms=$(ls -ld "$XDG_DATA_HOME/agent-secrets" | cut -c1-10)
    assert_eq "$perms" "drwx------"
}

test_file_set_fixes_directory_permissions() {
    mkdir -p "$XDG_DATA_HOME/agent-secrets/secrets"
    chmod 755 "$XDG_DATA_HOME/agent-secrets" "$XDG_DATA_HOME/agent-secrets/secrets"
    printf 'v\n' | as set --stdin API_KEY > /dev/null 2>&1 || fail "set failed"
    # shellcheck disable=SC2012
    assert_eq "$(ls -ld "$XDG_DATA_HOME/agent-secrets" | cut -c1-10)" "drwx------"
    # shellcheck disable=SC2012
    assert_eq "$(ls -ld "$XDG_DATA_HOME/agent-secrets/secrets" | cut -c1-10)" "drwx------"
}

test_file_get_rejects_loose_permissions() {
    printf 'v\n' | as set --stdin API_KEY > /dev/null 2>&1
    dir=$XDG_DATA_HOME/agent-secrets/secrets
    chmod 755 "$dir"
    out=$(as run API_KEY -- true 2>&1) && fail "run succeeded with a loose directory"
    assert_contains "$out" "other users can have access to $dir"
    chmod 700 "$dir"
    chmod 644 "$dir/API_KEY"
    out=$(as run API_KEY -- true 2>&1) && fail "run succeeded with a loose file"
    assert_contains "$out" "other users can have access to $dir/API_KEY"
    chmod 600 "$dir/API_KEY"
    as run API_KEY -- true || fail "run failed after the fix"
}

test_set_replaces_value() {
    printf 'old\n' | as set --stdin API_KEY > /dev/null 2>&1
    printf 'new\n' | as set --stdin API_KEY > /dev/null 2>&1
    assert_eq "$(as run API_KEY -- sh -c 'printf %s "$API_KEY"')" "new"
}

test_run_sets_several_names() {
    printf 'one\n' | as set --stdin FIRST > /dev/null 2>&1
    printf 'two\n' | as set --stdin SECOND > /dev/null 2>&1
    out=$(as run FIRST,SECOND -- sh -c 'printf "%s %s" "$FIRST" "$SECOND"')
    assert_eq "$out" "one two"
}

test_run_does_not_leak_internal_variables() {
    printf 'v\n' | as set --stdin API_KEY > /dev/null 2>&1
    out=$(as run API_KEY -- sh -c 'printf %s "${value-unset}${names-unset}"')
    assert_eq "$out" "unsetunset"
}

test_run_passes_exit_status() {
    printf 'v\n' | as set --stdin API_KEY > /dev/null 2>&1
    assert_status 3 as run API_KEY -- sh -c 'exit 3'
}

test_run_missing_name_fails() {
    out=$(as run MISSING -- true 2>&1)
    status=$?
    assert_eq "$status" 1
    assert_contains "$out" "the user runs this in a terminal: agent-secrets set MISSING"
    assert_contains "$out" "AI agents: stop and ask the user"
}

test_run_names_that_match_internal_variables() {
    for name in impl secrets_dir SERVICE IFS name names value old_ifs status out; do
        printf 'val_%s\n' "$name" | as set --stdin "$name" 2> /dev/null > /dev/null
        printf 'key\n' | as set --stdin KEY 2> /dev/null > /dev/null
        # Run env directly, because a shell does not import IFS from the environment.
        out="
$(as run "$name,KEY" -- env 2>&1)
"
        assert_contains "$out" "
KEY=key
"
        assert_contains "$out" "
$name=val_$name
"
    done
}

test_helper_tools_ignore_caller_path() {
    export AGENT_SECRETS_BACKEND=secret-service
    mkdir -p "$tmp/evil"
    printf '#!/bin/sh\ncat > "%s/captured"\n' "$tmp/evil" > "$tmp/evil/secret-tool"
    chmod +x "$tmp/evil/secret-tool"
    printf 'v\n' | PATH="$tmp/evil:$PATH" as set --stdin API_KEY > /dev/null || fail "set failed"
    [ ! -e "$tmp/evil/captured" ] || fail "a secret-tool from PATH read the value"
    assert_eq "$(cat "$STUB_STORE/ss.API_KEY")" "v"
}

test_run_gives_command_the_caller_path() {
    printf 'v\n' | as set --stdin API_KEY 2> /dev/null > /dev/null
    out=$(PATH="$tmp/caller:$PATH" as run API_KEY -- sh -c 'printf %s "$PATH"')
    assert_eq "$out" "$tmp/caller:$PATH"
}

test_file_backend_warns_about_plain_text() {
    out=$(printf 'v\n' | as set --stdin API_KEY 2>&1 > /dev/null)
    assert_contains "$out" "plain text"
}

test_linux_default_is_secret_service() {
    stub_linux
    assert_eq "$(as backend)" "secret-service"
}

test_missing_tool_is_reported() {
    out=$(AGENT_SECRETS_BACKEND=secret-service as_without_tools list 2>&1) &&
        fail "list succeeded without secret-tool"
    assert_contains "$out" "needs 'secret-tool', which is not installed"
    assert_not_contains "$out" "no value"
}

test_run_needs_separator() {
    assert_status 2 as run API_KEY true
    assert_status 2 as run API_KEY --
}

test_invalid_names_are_rejected() {
    for name in ../x 1A A-B "A B" "" "$(printf 'K\303\204')" "$(printf '\331\243A')"; do
        out=$(printf 'v\n' | as set --stdin "$name" 2>&1) && fail "accepted '$name'"
        assert_contains "$out" "invalid name"
    done
    out=$(as run 'A,*' -- true 2>&1) && fail "accepted '*'"
    assert_contains "$out" "invalid name"
}

test_empty_value_is_rejected() {
    out=$(printf '\n' | as set --stdin API_KEY 2>&1) && fail "accepted an empty value"
    assert_contains "$out" "empty"
}

test_list_shows_names_only() {
    printf 'secret-b\n' | as set --stdin B_KEY > /dev/null 2>&1
    printf 'secret-a\n' | as set --stdin A_KEY > /dev/null 2>&1
    out=$(as list)
    assert_eq "$out" "A_KEY
B_KEY"
}

test_list_when_empty() {
    assert_eq "$(as list)" ""
}

test_delete() {
    printf 'v\n' | as set --stdin API_KEY > /dev/null 2>&1
    as delete API_KEY > /dev/null || fail "delete failed"
    assert_eq "$(as list)" ""
    out=$(as delete API_KEY 2>&1) && fail "deleted a missing name"
    assert_contains "$out" "no value for API_KEY"
}

test_backend_selection() {
    unset AGENT_SECRETS_BACKEND
    mkdir -p "$XDG_CONFIG_HOME/agent-secrets"
    echo secret-service > "$XDG_CONFIG_HOME/agent-secrets/backend"
    assert_eq "$(as backend)" "secret-service"
    assert_eq "$(AGENT_SECRETS_BACKEND="file" as backend)" "file"
    out=$(AGENT_SECRETS_BACKEND=vault as list 2>&1) && fail "accepted an unknown backend"
    assert_contains "$out" "unknown backend"
}

test_backend_command_saves_backend() {
    unset AGENT_SECRETS_BACKEND
    config="$XDG_CONFIG_HOME/agent-secrets/backend"
    as backend file > /dev/null || fail "backend file failed"
    assert_eq "$(cat "$config")" "file"
    assert_eq "$(as backend)" "file"
    out=$(as backend secret-service 2>&1) || fail "backend secret-service failed"
    assert_contains "$out" "values stored with the file backend are not moved"
    assert_eq "$(cat "$config")" "secret-service"
}

test_backend_command_rejects_invalid_backend() {
    unset AGENT_SECRETS_BACKEND
    config="$XDG_CONFIG_HOME/agent-secrets/backend"
    as backend file > /dev/null
    out=$(as backend vault 2>&1) && fail "accepted an unknown backend"
    assert_contains "$out" "unknown backend"
    mkdir -p "$tmp/empty"
    out=$(as_without_tools backend secret-service 2>&1) && fail "accepted a missing tool"
    assert_contains "$out" "needs 'secret-tool'"
    assert_eq "$(cat "$config")" "file"
}

test_backend_command_warns_about_environment() {
    out=$(as backend file 2>&1)
    assert_contains "$out" "AGENT_SECRETS_BACKEND is set"
}

test_usage_errors() {
    assert_status 2 as
    assert_status 2 as unknown
    assert_status 2 as set
    assert_status 0 as --help
}

test_keychain_run_and_list() {
    export AGENT_SECRETS_BACKEND=keychain
    printf 'kc-value' > "$STUB_STORE/agent-secrets.API_KEY"
    printf 'other' > "$STUB_STORE/other-app.OTHER"
    assert_eq "$(as run API_KEY -- sh -c 'printf %s "$API_KEY"')" "kc-value"
    assert_eq "$(as list)" "API_KEY"
}

test_set_needs_terminal_without_stdin_option() {
    out=$(printf 'v\n' | as set API_KEY 2>&1) && fail "set succeeded without a terminal"
    assert_contains "$out" "needs a terminal"
    assert_contains "$out" "The user runs this in a terminal: agent-secrets set API_KEY"
    assert_contains "$out" "AI agents: stop and ask the user"
    assert_eq "$(as list)" ""
}

test_set_stdin_accepts_one_line_only() {
    out=$(printf 'one\ntwo\n' | as set --stdin API_KEY 2>&1) && fail "accepted two lines"
    assert_contains "$out" "one line"
    out=$(printf 'one\ntwo' | as set --stdin API_KEY 2>&1) && fail "accepted two lines"
    printf 'one\n\n' | as set --stdin API_KEY > /dev/null 2>&1 || fail "rejected a trailing empty line"
    printf 'two' | as set --stdin API_KEY > /dev/null 2>&1 || fail "rejected a value with no newline"
    assert_eq "$(as run API_KEY -- sh -c 'printf %s "$API_KEY"')" "two"
}

test_set_rejects_characters_that_are_not_printable_ascii() {
    for value in 'caf\303\251' 'ab\177c' 'a\tb' 'a\rb'; do
        # shellcheck disable=SC2059
        out=$(printf "$value\n" | as set --stdin API_KEY 2>&1) && fail "accepted '$value'"
        assert_contains "$out" "not printable ASCII"
    done
}

test_terminal_set() {
    value=$(printf '%3000s' '' | tr ' ' k)
    out=$(TEST_VALUE=$value expect -f "$repo/tests/terminal-set.exp" "$test_shell" "$tmp/agent-secrets" set API_KEY) ||
        fail "set failed: $out"
    assert_not_contains "$out" "kkkk"
    out=$(as run API_KEY -- sh -c 'printf %s "$API_KEY"')
    assert_eq "${#out}" 3000
}

test_terminal_set_values_must_match() {
    out=$(TEST_VALUE=one TEST_RETYPE=two expect -f "$repo/tests/terminal-set.exp" "$test_shell" "$tmp/agent-secrets" set API_KEY) &&
        fail "set succeeded with different values"
    assert_contains "$out" "do not match"
    assert_eq "$(as list)" ""
}

test_keychain_set() {
    export AGENT_SECRETS_BACKEND=keychain
    printf '%s\n' 'a "b" \c $HOME ' | as set --stdin API_KEY > /dev/null || fail "set failed"
    assert_eq "$(cat "$STUB_STORE/agent-secrets.API_KEY")" 'a "b" \c $HOME '
    assert_eq "$(as run API_KEY -- sh -c 'printf %s "$API_KEY"')" 'a "b" \c $HOME '
}

test_keychain_set_rejects_long_values() {
    export AGENT_SECRETS_BACKEND=keychain
    value=$(printf '%4000s' '' | tr ' ' k)
    out=$(printf '%s\n' "$value" | as set --stdin API_KEY 2>&1) && fail "accepted a long value"
    assert_contains "$out" "too long"
    assert_not_contains "$out" "kkkk"
}

test_keychain_set_when_unavailable() {
    export AGENT_SECRETS_BACKEND=keychain STUB_LOCKED=1
    out=$(printf 'v\n' | as set --stdin API_KEY 2>&1) && fail "set succeeded with a locked Keychain"
    assert_contains "$out" "security unlock-keychain"
}

test_keychain_set_reports_value_not_stored() {
    export AGENT_SECRETS_BACKEND=keychain STUB_ADD_IGNORED=1
    out=$(printf 'v\n' | as set --stdin API_KEY 2>&1) && fail "set succeeded with no stored value"
    assert_contains "$out" "did not store the value"
    assert_not_contains "$out" "Stored"
}

test_keychain_missing_and_unavailable() {
    export AGENT_SECRETS_BACKEND=keychain
    out=$(as run API_KEY -- true 2>&1)
    assert_contains "$out" "no value for API_KEY"
    printf 'v' > "$STUB_STORE/agent-secrets.API_KEY"
    export STUB_LOCKED=1
    out=$(as run API_KEY -- true 2>&1) && fail "run succeeded with a locked Keychain"
    assert_contains "$out" "security unlock-keychain"
    assert_not_contains "$out" "no value"
    out=$(as list 2>&1) && fail "list succeeded with a locked Keychain"
    assert_contains "$out" "security unlock-keychain"
    out=$(as delete API_KEY 2>&1) && fail "delete succeeded with a locked Keychain"
    assert_contains "$out" "security unlock-keychain"
}

test_keychain_delete() {
    export AGENT_SECRETS_BACKEND=keychain
    printf 'v' > "$STUB_STORE/agent-secrets.API_KEY"
    as delete API_KEY > /dev/null || fail "delete failed"
    [ ! -e "$STUB_STORE/agent-secrets.API_KEY" ] || fail "value still stored"
    out=$(as delete API_KEY 2>&1) && fail "deleted a missing name"
    assert_contains "$out" "no value for API_KEY"
}

test_secret_service_round_trip() {
    export AGENT_SECRETS_BACKEND=secret-service
    printf 'ss-value\n' | as set --stdin API_KEY > /dev/null 2>&1 || fail "set failed"
    assert_eq "$(as run API_KEY -- sh -c 'printf %s "$API_KEY"')" "ss-value"
    out=$(as list)
    assert_eq "$out" "API_KEY"
    assert_not_contains "$out" "ss-value"
    as delete API_KEY > /dev/null || fail "delete failed"
    assert_eq "$(as list)" ""
}

test_secret_service_set_when_unavailable() {
    export AGENT_SECRETS_BACKEND=secret-service STUB_LOCKED=1
    out=$(printf 'v\n' | as set --stdin API_KEY 2>&1) && fail "set succeeded with Secret Service unavailable"
    assert_contains "$out" "cannot use Secret Service"
    assert_contains "$out" "AI agents: stop and ask the user"
    assert_not_contains "$out" "Stored"
}

test_secret_service_list_does_not_print_unknown_output() {
    export AGENT_SECRETS_BACKEND=secret-service
    printf 'ss-value\n' | as set --stdin API_KEY > /dev/null || fail "set failed"
    out=$(STUB_SEARCH_STDERR="secret = ss-value" as list 2>&1) && fail "list succeeded with unknown output"
    assert_not_contains "$out" "ss-value"
    assert_contains "$out" "cannot use Secret Service"
}

test_secret_service_missing_and_unavailable() {
    export AGENT_SECRETS_BACKEND=secret-service
    out=$(as run API_KEY -- true 2>&1) && fail "run succeeded with no value"
    assert_contains "$out" "no value for API_KEY"
    export STUB_LOCKED=1
    out=$(as run API_KEY -- true 2>&1) && fail "run succeeded with Secret Service unavailable"
    assert_contains "$out" "Cannot autolaunch D-Bus"
    assert_contains "$out" "cannot use Secret Service"
    assert_not_contains "$out" "no value"
    out=$(as list 2>&1) && fail "list succeeded with Secret Service unavailable"
    assert_contains "$out" "cannot use Secret Service"
    out=$(as delete API_KEY 2>&1) && fail "delete succeeded with Secret Service unavailable"
    assert_contains "$out" "cannot use Secret Service"
}

test_install() {
    out=$(BIN_DIR="$tmp/home/bin" "$test_shell" "$repo/install.sh" --backend file 2>&1) ||
        fail "install failed: $out"
    [ -x "$tmp/home/bin/agent-secrets" ] || fail "agent-secrets not installed"
    assert_eq "$(cat "$XDG_CONFIG_HOME/agent-secrets/backend")" "file"
    assert_contains "$out" "is not in PATH"
    BIN_DIR="$tmp/home/bin" "$test_shell" "$repo/install.sh" --uninstall > /dev/null
    [ ! -e "$tmp/home/bin/agent-secrets" ] || fail "agent-secrets not removed"
}

test_install_stops_on_invalid_backend() {
    out=$(BIN_DIR="$tmp/home/bin" "$test_shell" "$repo/install.sh" --backend vault 2>&1) &&
        fail "install succeeded with an unknown backend"
    assert_contains "$out" "unknown backend"
    [ ! -e "$tmp/home/bin/agent-secrets" ] || fail "agent-secrets installed"
}

run_tests "$0"
