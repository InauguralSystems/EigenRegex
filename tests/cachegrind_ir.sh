# Shared by the linearity gate and its mutation checks. Call from the tree
# containing the regex.eigs being measured. The only stdout is one Ir count.
cachegrind_ir() {
    local prefix=$1 runtime=$2 mode=$3 row=$4 size=$5
    local program=tests/test_re2_linear.eigs file cmd exe magic selected=
    local suffix=" $program $mode $row $size"

    # EigenScript 0.49 draws a random hash key per process, which moves Ir
    # by about 0.05% from run to run. Pin it so the A/A gates compare equal
    # counts. Older runtimes ignore the variable. A caller's own pin wins.
    local hash_key=${EIGS_HASH_KEY:-0123456789abcdef0123456789abcdef}

    # A caller can put a script on PATH that records the interpreter's exit
    # status. Follow its execs without mixing the shell's counts into the VM.
    if ! EIGS_HASH_KEY=$hash_key valgrind --tool=cachegrind --trace-children=yes \
        --cachegrind-out-file="$prefix.%p.out" --log-file="$prefix.%p.log" \
        "$runtime" "$program" "$mode" "$row" "$size" >"$prefix.stdout" 2>&1 ||
        grep -q 'FAIL' "$prefix.stdout" ||
        ! grep -Eq "^result feature=[^ ]+ size=$size OK$" "$prefix.stdout"; then
        cat "$prefix.stdout" >&2
        echo "measurement row=$row size=$size mode=$mode FAIL" >&2
        return 1
    fi
    for file in "$prefix".*.out; do
        [ -f "$file" ] || continue
        cmd=$(sed -n 's/^cmd: //p' "$file") || return 1
        [[ $cmd == *"$suffix" ]] || continue
        exe=$(command -v -- "${cmd%"$suffix"}") || continue
        # Cachegrind records a script as either '/bin/bash script' or
        # 'script', depending on its shebang. Neither is the VM binary.
        [ -f "$exe" ] && [ -x "$exe" ] || continue
        magic=$(head -c 2 "$exe") || return 1
        [ "$magic" != '#!' ] || continue
        if [ -n "$selected" ]; then
            echo "multiple runtime profiles for$suffix" >&2
            return 1
        fi
        selected=$file
    done
    if [ -z "$selected" ]; then
        echo "no runtime profile for$suffix" >&2
        return 1
    fi
    awk '
        /^events:/ { ir = ($2 == "Ir") }
        /^summary:/ { count = $2; summaries++ }
        END {
            if (!ir || summaries != 1 || count !~ /^[0-9]+$/ || count <= 0) exit 1
            print count
        }
    ' "$selected" || { echo "invalid Cachegrind summary for$suffix" >&2; return 1; }
}
