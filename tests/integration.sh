#!/bin/sh
# Test agent-secrets against the real secret store of the selected backend.
# The tests add and delete one value named AGENT_SECRETS_TEST_<pid>. Other values are not changed.
# Commands in single quotes run in the child shell that agent-secrets starts.
# shellcheck disable=SC2016
set -u

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
name=AGENT_SECRETS_TEST_$$
value='test value $HOME "quoted" back\\slash'

# shellcheck source=tests/lib.sh
. "$repo/tests/lib.sh"

as() {
    "$repo/agent-secrets" "$@"
}

backend=$(as backend) || exit 1
echo "Backend: $backend"

store_value() {
    if [ "$backend" = keychain ]; then
        # The security prompt reads from a terminal and discards input sent before the prompt,
        # so expect(1) waits for each prompt.
        TEST_VALUE=$value expect -f "$repo/tests/keychain-set.exp" "$repo/agent-secrets" "$name" > /dev/null
    else
        printf '%s\n' "$value" | as set "$name" > /dev/null
    fi
}

setup() {
    as delete "$name" > /dev/null 2>&1
}
trap setup EXIT

test_set_and_run() {
    store_value || fail "set failed"
    out=$(as run "$name" -- sh -c "printf %s \"\$$name\"")
    assert_eq "$out" "$value"
}

test_list_shows_name_and_not_value() {
    store_value || fail "set failed"
    out=$(as list) || fail "list failed"
    assert_contains "$out" "$name"
    assert_not_contains "$out" "test value"
}

test_set_replaces_value() {
    store_value || fail "set failed"
    value='second value'
    store_value || fail "second set failed"
    out=$(as run "$name" -- sh -c "printf %s \"\$$name\"")
    assert_eq "$out" "second value"
}

test_long_value() {
    # The macOS security prompt keeps only 128 characters.
    value=$(printf '%200s' '' | tr ' ' k)
    store_value || fail "set failed"
    out=$(as run "$name" -- sh -c "printf %s \"\$$name\"")
    assert_eq "${#out}" 200
}

test_delete() {
    store_value || fail "set failed"
    as delete "$name" > /dev/null || fail "delete failed"
    out=$(as list) || fail "list failed"
    assert_not_contains "$out" "$name"
    out=$(as run "$name" -- true 2>&1) && fail "run succeeded after delete"
    assert_contains "$out" "no value for $name"
}

test_missing_value() {
    out=$(as delete "$name" 2>&1) && fail "deleted a missing value"
    assert_contains "$out" "no value for $name"
}

run_tests "$0"
