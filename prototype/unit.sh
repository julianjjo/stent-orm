#!/bin/bash
# Runs the #[test] functions of each NAME_test.blood given, by default the ones that need no server.
#
# `blood test` is not used: with the pinned compiler it crashes after a few tests, only finds
# modules in /tmp, throws away the failure messages and counts a compile error as a passed
# #[should_panic]. Instead, the tests are appended to the code they test (minus its `main`, so
# they reach its private functions) and each one runs in its own process, because a failed
# assert aborts.
#
# It also reports which lines of the code under test ran, and fails if they are less than
# MIN_COVERAGE percent. Not counted: the tests, `demo` and `main` (check*.sh run those two).
# Blood has no coverage tool, but the LLVM IR it leaves in build/ has line numbers, so clang can
# add its gcov counters to it. A function's shared exit can count as its first `return` line.
# Generic functions are not counted either: Blood gives line numbers only to the generic version,
# which never runs, and not to the copies made for each type. SKIP_COVERAGE names files of test code.
set -euo pipefail
[ $# -gt 0 ] || set -- common_test sqlite_test mysql_test postgres_test
failed=0
rm -f unit_*.gcda lines.txt
# The lines of every generic function, as "file line".
awk '!inside && /^ *(pub )?fn [a-z0-9_]+</ { inside = 1; match($0, /^ */); end = "^" substr($0, 1, RLENGTH) "}"; if (/}$/) end = "" }
    inside { print FILENAME, FNR; if ($0 ~ end) inside = 0 }' ./*.blood | sed 's#^\./##' >generic.txt
for f in ${SKIP_COVERAGE:-}; do awk -v f="$f" '{ print f, FNR }' "$f"; done >>generic.txt
for suite in "$@"; do
    module=${suite%_test}
    module=${module%_server}
    tests=$(sed -n '/^#\[test\]$/{n;s/^fn \([a-z0-9_]*\)() {.*/\1/p}' "$suite.blood")
    # A test the line above cannot read would otherwise be skipped in silence.
    if [ -z "$tests" ] || [ "$(wc -l <<<"$tests")" != "$(grep -c '#\[test\]' "$suite.blood")" ]; then
        echo "FAILED $suite: some #[test] has no plain 'fn name() {' on the next line"; exit 1
    fi
    {
        sed '/^fn demo(/,$d; /^fn main()/,$d' "$module.blood"
        cat "$suite.blood"
        echo 'fn main() -> i32 {'
        echo '    let t: &str = args_get(1);'
        echo '    if t == "canary" { assert_eq_int(1, 2); return 0; }'
        for t in $tests; do echo "    if t == \"$t\" { $t(); return 0; }"; done
        echo '    99'
        echo '}'
    } >"unit_$suite.blood"
    # Only the ORM has it, and says there why.
    if [ -f check_calls.sh ]; then bash check_calls.sh "unit_$suite.blood"; fi
    /opt/blood/blood build --no-cache --no-parallel "unit_$suite.blood" >build.log 2>&1 || { cat build.log; exit 1; }
    # (--no-parallel: see stent/test.sh.)
    # Blood leaves some calls without a location, and clang then drops all of them: use line 0.
    awk '/^define/ { sp = match($0, /!dbg ![0-9]+/) ? substr($0, RSTART + 5, RLENGTH - 5) : "" }
        sp != "" && / call / && !/!dbg/ { $0 = $0 ", !dbg !DILocation(line: 0, scope: " sp ")" }
        { print }' "build/debug/unit_$suite.ll" >"unit_$suite.ll"
    printf '!llvm.gcov = !{!999999}\n!999999 = !{!"%s.gcno", !"%s.gcda", !0}\n' \
        "$PWD/unit_$suite" "$PWD/unit_$suite" >>"unit_$suite.ll"
    clang-18 -Wno-override-module --coverage "unit_$suite.ll" "$BLOOD_RUST_RUNTIME" \
        -Wl,-z,muldefs -lm -ldl -lpthread -pie -o "unit_$suite"
    # If a wrong assert stopped failing, every test would pass.
    if out=$("./unit_$suite" canary 2>&1); then echo "FAILED $suite: asserts do nothing"; exit 1; fi
    for t in $tests; do
        if out=$("./unit_$suite" "$t" 2>&1); then
            echo "ok     $suite $t"
        else
            echo "FAILED $suite $t: $out"
            failed=$((failed + 1))
        fi
    done
    # The code under test comes first in the file, so its line numbers are those of the module.
    last=$(sed '/^fn demo(/,$d; /^fn main()/,$d' "$module.blood" | wc -l)
    llvm-cov-18 gcov -t "unit_$suite.gcda" | awk -F: -v own="unit_$suite.blood" -v module="$module.blood" -v last="$last" '
        $3 == "Source" { file = $4 == own ? module : $4; max = $4 == own ? last : 1e9 }
        $2 + 0 > 0 && $2 + 0 <= max && $1 !~ /-$/ { print file, $2 + 0, ($1 ~ /#/ ? 0 : 1) }' >>lines.txt
done
[ $failed = 0 ] || { echo "$failed unit tests FAILED"; exit 1; }
# A line counts as run if any suite ran it.
awk 'FILENAME == "generic.txt" { skip[$1 " " $2]; next } !(($1 " " $2) in skip)' generic.txt lines.txt | sort -k1,1 -k2,2n | awk -v min="${MIN_COVERAGE:-0}" '
    { key = $1 " " $2; if (!(key in ran)) { order[++n] = key; ran[key] = 0; total[$1]++ } if ($3) ran[key] = 1 }
    END {
        for (i = 1; i <= n; i++) {
            split(order[i], k, " ")
            if (ran[order[i]]) { hit[k[1]]++; hits++ } else missed[k[1]] = missed[k[1]] " " k[2]
        }
        for (f in total) printf "coverage %5.1f%% %s, lines not run:%s\n", 100 * hit[f] / total[f], f, missed[f]
        if (!n) { print "FAILED: no coverage data"; exit 1 }
        printf "coverage %5.1f%% total, minimum %s%%\n", 100 * hits / n, min
        if (100 * hits < min * n) { print "FAILED: coverage is below the minimum"; exit 1 }
    }'
echo "UNIT PASS"
