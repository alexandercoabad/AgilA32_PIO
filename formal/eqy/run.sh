#!/bin/sh
# Usage: formal/eqy/run.sh <final netlist .v> [work dir]
# Needs yosys, eqy, sby (OSS CAD Suite) and git. Prints the result per partition and a summary.
# Exit 0 only if every partition that is not listed in expected_unproven.txt is proven and no listed one has become unexpected.
set -e
NET=$(realpath "$1")
HERE=$(cd "$(dirname "$0")" && pwd)
W=${2:-$HERE/work}
PDK_COMMIT=e73adb4045731ddec21634146d536380057f6a26
mkdir -p "$W" && cd "$W"
LIB=${STDCELL_LIB:-}
if [ -z "$LIB" ]; then
  if [ ! -d pdk ]; then
    git clone -q --filter=blob:none --no-checkout https://github.com/IHP-GmbH/IHP-Open-PDK pdk
    (cd pdk && git sparse-checkout set ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib && git checkout -q "$PDK_COMMIT")
  fi
  LIB=$W/pdk/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib
fi
python3 "$HERE/make_cells.py" "$LIB" "$NET" cells.v netlist.v
REPO=$(cd "$HERE/../.." && pwd)
mkdir -p "$W/job" && cp cells.v netlist.v "$W/job/"
sed "s#@SRC@#$REPO/src#g;s#@HERE@#$HERE#g" "$HERE/agila.eqy" > "$W/job/agila.eqy"
cd "$W/job"
rm -rf agila
set +e
eqy -f -k -j2 agila.eqy | tee eqy.log
set -e
# a partition counts as unproven if eqy reports FAIL for it or its engine crashed on it (e.g. no solver for the trace)
FAILED=$( (grep "^EQY.*Failed to prove equivalence of partition" eqy.log | sed 's/.*partition //'; \
           grep "^EQY.*Execution of strategy .* on partition .* encountered an error" eqy.log | sed "s/.*on partition '\([^']*\)'.*/\1/") | sort -u )
PROVED=$(grep -c "run: Proved equivalence of partition" eqy.log || true)
TOTAL=$(grep -c . agila/partition.list 2>/dev/null || echo 0)
NFAIL=$(echo "$FAILED" | grep -c . || true)
echo "partitions: $TOTAL, proved: $PROVED, unproven: $NFAIL"
echo "$FAILED" | sed 's/^/  unproven: /'
if [ "$TOTAL" -eq 0 ] || [ "$((PROVED + NFAIL))" -ne "$TOTAL" ]; then echo "eqy did not run every partition (see above)"; exit 1; fi
UNEXPECTED=$(echo "$FAILED" | grep -v -x -F -f "$HERE/expected_unproven.txt" || true)
if [ -n "$UNEXPECTED" ]; then echo "UNEXPECTED unproven partitions:"; echo "$UNEXPECTED"; exit 1; fi
echo "OK: only the known-unproven partitions remain"
