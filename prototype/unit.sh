#!/bin/bash
# Runs the #[test] functions of each NAME_test.blood given, by default the ones that need no server.
#
# `blood test` is not used: with the pinned compiler it crashes after a few tests, only finds
# modules in /tmp, throws away the failure messages and counts a compile error as a passed
# #[should_panic]. Instead, the tests are appended to the code they test (minus its `main`, so
# they reach its private functions) and each one runs in its own process, because a failed
# assert aborts.
set -euo pipefail
[ $# -gt 0 ] || set -- common_test sqlite_test mysql_test postgres_test
failed=0
for suite in "$@"; do
    module=${suite%_test}
    module=${module%_server}
    tests=$(sed -n '/^#\[test\]$/{n;s/^fn \([a-z0-9_]*\)() {.*/\1/p}' "$suite.blood")
    # A test the line above cannot read would otherwise be skipped in silence.
    if [ -z "$tests" ] || [ "$(wc -l <<<"$tests")" != "$(grep -c '#\[test\]' "$suite.blood")" ]; then
        echo "FAILED $suite: some #[test] has no plain 'fn name() {' on the next line"; exit 1
    fi
    {
        sed '/^fn main()/,$d' "$module.blood"
        cat "$suite.blood"
        echo 'fn main() -> i32 {'
        echo '    let t: &str = args_get(1);'
        echo '    if t == "canary" { assert_eq_int(1, 2); return 0; }'
        for t in $tests; do echo "    if t == \"$t\" { $t(); return 0; }"; done
        echo '    99'
        echo '}'
    } >"unit_$suite.blood"
    /opt/blood/blood build --no-cache "unit_$suite.blood" >build.log 2>&1 || { cat build.log; exit 1; }
    # If a wrong assert stopped failing, every test would pass.
    if out=$("./build/debug/unit_$suite" canary 2>&1); then echo "FAILED $suite: asserts do nothing"; exit 1; fi
    for t in $tests; do
        if out=$("./build/debug/unit_$suite" "$t" 2>&1); then
            echo "ok     $suite $t"
        else
            echo "FAILED $suite $t: $out"
            failed=$((failed + 1))
        fi
    done
done
[ $failed = 0 ] || { echo "$failed unit tests FAILED"; exit 1; }
echo "UNIT PASS"
