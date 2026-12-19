#!/usr/bin/env bash
# Exercise the same profiler used by the linearity and mutation tests.
set -eu
cd "$(dirname "$0")/.."
source tests/cachegrind_ir.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export RUNTIME="${EIGENSCRIPT:-eigenscript}" RECEIPT="$tmp/calls"
cat > "$tmp/launcher" <<'SH'
#!/bin/bash
case $ACTION in
    missing) echo "result feature=boundary size=128 OK"; exit 0 ;;
    double) "$RUNTIME" "$@" || exit 1 ;;
esac
"$RUNTIME" "$@"
rc=$?
echo "$* rc=$rc" >> "$RECEIPT"
if [ "$ACTION" = error ]; then exit 7; fi
exit "$rc"
SH
chmod +x "$tmp/launcher"

direct=$(cachegrind_ir "$tmp/direct" "$RUNTIME" CALL 0 128)
export ACTION=single
wrapped=$(cachegrind_ir "$tmp/wrapped" "$tmp/launcher" CALL 0 128)
test "$(cat "$RECEIPT")" = "tests/test_re2_linear.eigs CALL 0 128 rc=0"
# The launcher runs the VM under bash, so the two runs see different
# environments (SHLVL, _, ACTION), and the VM's Ir moves by up to about
# 0.02% with the environment's layout on EigenScript 0.49. Allow 0.05%:
# this check proves the right profile is picked, which a wrong pick (the
# shell's counts) misses by orders of magnitude. The same-environment A/A
# in test_re2_linear.sh keeps its 0.01%.
diff=$((direct > wrapped ? direct - wrapped : wrapped - direct))
if (( diff * 2000 > direct )); then
    echo "Cachegrind counts differ: direct=$direct wrapped=$wrapped" >&2
    exit 1
fi
for ACTION in missing double error; do
    if cachegrind_ir "$tmp/$ACTION" "$tmp/launcher" CALL 0 128 2>"$tmp/err"; then
        echo "Cachegrind accepted launcher action $ACTION" >&2
        exit 1
    fi
    case $ACTION in
        missing) expected='no runtime profile' ;;
        double) expected='multiple runtime profiles' ;;
        error) expected='measurement row=0 size=128 mode=CALL FAIL' ;;
    esac
    grep -qF "$expected" "$tmp/err" || { cat "$tmp/err" >&2; exit 1; }
done
echo "Cachegrind launcher checks passed (direct=$direct wrapped=$wrapped)"
