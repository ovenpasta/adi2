#!/usr/bin/env bash
# The names of the source files among DIRS that UNITS need, themselves
# included, one a line: the source list of adi_app.gpr. A unit that isn't in
# DIRS is the library's or the runtime's.
# Usage: sources.sh "DIR..." UNIT...
set -euo pipefail

read -r -a dirs <<< "$1"
shift
queue=("$@")
declare -A seen
while [ ${#queue[@]} -gt 0 ]; do
    unit=${queue[0],,}
    queue=("${queue[@]:1}")
    [ -z "${seen[$unit]:-}" ] || continue
    seen[$unit]=1
    [[ $unit != *.* ]] || queue+=("${unit%.*}")
    for dir in "${dirs[@]}"; do
        for file in "$dir/${unit//./-}".ad[sb]; do
            [ -f "$file" ] || continue
            basename "$file"
            #  With clauses, one or more names each, on one line or several
            mapfile -t -O ${#queue[@]} queue < <(
                sed 's/--.*//' "$file" | tr -s ' \t\n' ' ' | tr ';' '\n' |
                    sed -nE 's/^ ?((limited|private) )*with ([A-Za-z0-9_., ]+)$/\3/Ip' |
                    tr -d ' ' | tr ',' '\n')
        done
    done
done
