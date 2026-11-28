# Assertions and a test runner for the agent-secrets test scripts.
# A script that sources this file defines setup() and test_* functions, then calls run_tests "$0".

count=0
failures=0

fail() {
    printf '    %s\n' "$*" >&2
    exit 1
}

assert_eq() {
    [ "$1" = "$2" ] || fail "expected '$2', got '$1'"
}

assert_contains() {
    case $1 in
    *"$2"*) ;;
    *) fail "expected output to contain '$2', got '$1'" ;;
    esac
}

assert_not_contains() {
    case $1 in
    *"$2"*) fail "expected output not to contain '$2', got '$1'" ;;
    esac
}

assert_status() {
    expected=$1
    shift
    "$@" < /dev/null > /dev/null 2>&1
    status=$?
    [ "$status" -eq "$expected" ] || fail "expected exit $expected from '$*', got $status"
}

run_test() {
    count=$((count + 1))
    setup
    (
        set -u
        "$1"
    )
    # The status is read after the subshell, because 'if' would turn off 'set -e' inside it.
    # shellcheck disable=SC2181
    if [ $? -eq 0 ]; then
        printf 'ok %d - %s\n' "$count" "$1"
    else
        printf 'not ok %d - %s\n' "$count" "$1"
        failures=$((failures + 1))
    fi
}

run_tests() {
    # shellcheck disable=SC2013
    for t in $(sed -n 's/^\(test_[a-z0-9_]*\)().*/\1/p' "$1"); do
        run_test "$t"
    done
    printf '%d tests, %d failed\n' "$count" "$failures"
    [ "$failures" -eq 0 ]
}
