#!/bin/bash
# Fails if Blood would mix up two calls to generic functions, such as `col` or `stent.find`, of the
# program given, for example: bash check_calls.sh main.blood
#
# The compiler tells them apart only by how many bytes of their own file come before them. If two
# files of a program have one at the same place, the second gets the types of the first, without a
# warning. It then reads a text as a number, or crashes. Any change before one of them, such as a
# line of comment, separates them.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$1")"
files=("$(basename "$1")")
for ((i = 0; i < ${#files[@]}; i++)); do
    for m in $(sed -n 's/^ *\(pub \)\{0,1\}mod \([A-Za-z0-9_]*\);.*/\2.blood/p' "${files[i]}"); do
        [[ " ${files[*]} " == *" $m "* ]] || files+=("$m")
    done
done
# Lines of "def file name" for generic functions, "method name", "use file name module", and
# "call file byte text" for whatever has the name of one, with the byte where a.b.c(...) starts.
names=$(grep -ho '\bfn [A-Za-z0-9_]*<' "${files[@]}" | sed 's/^fn //; s/<$//' | sort -u | paste -sd'|')
[ -n "$names" ] || exit 0
{
    grep -HoE '^(pub )?fn [A-Za-z0-9_]+<' "${files[@]}" | sed -E 's/^(.*)\.blood:.*fn (.*)<$/def \1 \2/' || true
    grep -hoE '^ +(pub )?fn [A-Za-z0-9_]+<' "${files[@]}" | sed -E 's/^.*fn (.*)<$/method \1/' || true
    for f in "${files[@]}"; do
        # A list of names can take several lines.
        tr '\n' ' ' <"$f" | grep -oE '\buse [a-z0-9_]+\.\{[^}]*\}' | sed -E 's/use ([a-z0-9_]+)\.\{(.*)\}/\1,\2/; s/ //g' |
            awk -F, -v f="${f%.blood}" '{ for (i = 2; i <= NF; i++) print "use", f, $i, $1 }' || true
    done
    grep -HobE "([A-Za-z0-9_]+\.)*\b($names)(::<[^()]*>)?\(" "${files[@]}" | sed -E 's/^(.*)\.blood:([0-9]+):(.*)$/call \1 \2 \3/' | sort -s -k3,3n || true
} | awk '
    $1 == "def" { generic[$2, $3] = 1 }
    $1 == "method" { method[$2] = 1 }
    $1 == "use" { from[$2, $3] = $4 }
    $1 == "call" {
        file = $2; at = $3; text = $4; sub(/(::<.*)?\($/, "", text)
        n = split(text, part, "."); name = part[n]
        if (n == 1) ok = ((file, name) in generic) || ((from[file, name], name) in generic)
        else if (n == 2 && ((part[1], name) in generic)) ok = 1
        else { ok = name in method; at += length(text) - length(name) } # a method counts from its name
        if (!ok) next
        if (at in seen && seen[at] != file) {
            print "FAILED: " seen[at] ".blood and " file ".blood both have a generic call at byte " at ": " what[at] "(...) and " text "(...). Add a line of comment before one of them."
            bad = 1
        }
        seen[at] = file; what[at] = text
    }
    END { exit bad }'
