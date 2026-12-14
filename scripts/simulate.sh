#!/usr/bin/env bash
# Regenerate model vectors, compile and run the self-checking SystemVerilog benches.
#
# Usage: scripts/simulate.sh [options]
#   --bench NAME       system (default), vibration_top, fir_engine, energy_accumulator,
#                      stream_fifo, axis_input, axis_output, or all
#   --lanes N          LANES for vibration_top/system (1, 4 or 16; default 4)
#   --fifo-depth N     FIFO_DEPTH for vibration_top/system (default 4)
#   --seed N           +SEED plusarg for every bench (default 6463)
#   --sim NAME         auto (default), icarus, xsim or verilator
#   --build DIR        output directory (default build/sim/L<lanes>_s<seed>)
#   --python EXE       Python interpreter (default: $PYTHON, python3 or python)
#
# Every run directory gets the staged inputs and a sim.log; a run passes only if its log contains
# "TEST PASSED" and no "TEST FAILED". The system bench also writes demo_table.md.
# Exit status is non-zero if any bench fails.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BENCH=system
LANES=4
FIFO_DEPTH=4
SEED=6463
SIM="${SIM:-auto}"
BUILD=""
PY="${PYTHON:-}"

usage() { sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --bench)      BENCH="$2"; shift 2 ;;
        --lanes)      LANES="$2"; shift 2 ;;
        --fifo-depth) FIFO_DEPTH="$2"; shift 2 ;;
        --seed)       SEED="$2"; shift 2 ;;
        --sim)        SIM="$2"; shift 2 ;;
        --build)      BUILD="$2"; shift 2 ;;
        --python)     PY="$2"; shift 2 ;;
        -h|--help)    usage; exit 0 ;;
        *)            echo "simulate.sh: unknown option '$1'" >&2; usage >&2; exit 2 ;;
    esac
done

case "$LANES" in 1|4|16) ;; *) echo "simulate.sh: --lanes must be 1, 4 or 16" >&2; exit 2 ;; esac

if [[ -z "$PY" ]]; then
    for candidate in python3 python; do
        if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c "import sys; sys.exit(sys.version_info < (3, 8))" 2>/dev/null; then
            PY="$candidate"
            break
        fi
    done
fi
[[ -n "$PY" ]] || { echo "simulate.sh: Python 3.8+ not found (set --python)" >&2; exit 2; }

find_tool() {
    local name
    for name in "$@"; do
        if command -v "$name" >/dev/null 2>&1; then echo "$name"; return 0; fi
    done
    return 1
}

if [[ "$SIM" == auto ]]; then
    if find_tool iverilog >/dev/null; then SIM=icarus
    elif find_tool xvlog xvlog.bat >/dev/null; then SIM=xsim
    elif find_tool verilator >/dev/null; then SIM=verilator
    else echo "simulate.sh: no simulator found (need iverilog, xvlog or verilator on PATH)" >&2; exit 2
    fi
fi
case "$SIM" in
    icarus)    IVERILOG="$(find_tool iverilog)"; VVP="$(find_tool vvp)" ;;
    xsim)      XVLOG="$(find_tool xvlog xvlog.bat)"; XELAB="$(find_tool xelab xelab.bat)"; XSIM="$(find_tool xsim xsim.bat)" ;;
    verilator) VERILATOR="$(find_tool verilator)" ;;
    *)         echo "simulate.sh: unknown simulator '$SIM'" >&2; exit 2 ;;
esac

[[ -n "$BUILD" ]] || BUILD="$REPO/build/sim/L${LANES}_s${SEED}"
mkdir -p "$BUILD"
BUILD="$(cd "$BUILD" && pwd)"

RTL_ALL=("$REPO/rtl/stream_fifo.sv" "$REPO/rtl/fir_engine.sv" "$REPO/rtl/energy_accumulator.sv"
         "$REPO/rtl/axis_input.sv" "$REPO/rtl/axis_output.sv" "$REPO/rtl/vibration_top.sv")
declare -a RESULTS=()
FAILED=0

tool_versions() {
    {
        echo "date: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
        echo "python: $("$PY" --version 2>&1)"
        case "$SIM" in
            icarus)    echo "simulator: $("$IVERILOG" -V 2>&1 | head -n 1)" ;;
            xsim)      echo "simulator: $("$XVLOG" --version 2>&1 | head -n 1)" ;;
            verilator) echo "simulator: $("$VERILATOR" --version 2>&1 | head -n 1)" ;;
        esac
        echo "options: bench=$BENCH lanes=$LANES fifo_depth=$FIFO_DEPTH seed=$SEED sim=$SIM"
    } > "$BUILD/tools.txt"
    cat "$BUILD/tools.txt"
}

# gen_vectors KIND -> prints the vector directory (canonical, order or extreme taps)
gen_vectors() {
    local kind="$1" taps_dir out
    if [[ "$kind" == canonical ]]; then
        out="$BUILD/vectors"
        "$PY" "$REPO/model/golden.py" vectors --out "$out" >&2
    else
        taps_dir="$BUILD/testtaps/$kind"
        out="$BUILD/vectors_$kind"
        "$PY" "$REPO/model/golden.py" testtaps --kind "$kind" --out "$taps_dir" >&2
        "$PY" "$REPO/model/golden.py" vectors --taps-dir "$taps_dir" --out "$out" >&2
    fi
    echo "$out"
}

stage_taps() {
    local kind="$1" dir="$2"
    if [[ "$kind" == canonical ]]; then
        cp "$REPO/model/low.mem" "$REPO/model/high.mem" "$dir/"
    else
        cp "$BUILD/testtaps/$kind/low.mem" "$BUILD/testtaps/$kind/high.mem" "$dir/"
    fi
}

# compile_run TOP DIR PARAMS(0/1) FILES... ; runs inside DIR, log in DIR/sim.log
compile_run() {
    local top="$1" dir="$2" with_params="$3"
    shift 3
    local -a files=("$@") params=()
    (
        cd "$dir"
        case "$SIM" in
            icarus)
                [[ "$with_params" == 1 ]] && params=(-P "$top.LANES=$LANES" -P "$top.FIFO_DEPTH=$FIFO_DEPTH")
                "$IVERILOG" -g2012 -Wall -s "$top" ${params[@]+"${params[@]}"} -o sim.vvp "${files[@]}"
                "$VVP" -n sim.vvp "+SEED=$SEED"
                ;;
            xsim)
                [[ "$with_params" == 1 ]] && params=(-generic_top "LANES=$LANES" -generic_top "FIFO_DEPTH=$FIFO_DEPTH")
                "$XVLOG" -sv "${files[@]}"
                "$XELAB" "$top" -s "${top}_snap" ${params[@]+"${params[@]}"}
                "$XSIM" "${top}_snap" -R -testplusarg "SEED=$SEED"
                ;;
            verilator)
                [[ "$with_params" == 1 ]] && params=("-GLANES=$LANES" "-GFIFO_DEPTH=$FIFO_DEPTH")
                "$VERILATOR" --binary --timing -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL \
                    --top-module "$top" ${params[@]+"${params[@]}"} -Mdir obj_dir "${files[@]}"
                "./obj_dir/V$top" "+SEED=$SEED"
                ;;
        esac
    ) > "$dir/sim.log" 2>&1 || true
}

record() {
    local label="$1" dir="$2"
    if grep -q "TEST PASSED" "$dir/sim.log" && ! grep -q "TEST FAILED" "$dir/sim.log"; then
        RESULTS+=("PASS  $label  ($dir/sim.log)")
    else
        RESULTS+=("FAIL  $label  ($dir/sim.log)")
        FAILED=1
        echo "---- last lines of $dir/sim.log ----"
        tail -n 25 "$dir/sim.log" || true
    fi
    grep -E "TEST (PASSED|FAILED)" "$dir/sim.log" || echo "$label: no TEST PASSED/FAILED line (compile error or crash?)"
}

run_unit() {
    local name="$1"; local dir="$BUILD/$name"
    mkdir -p "$dir"
    echo "== $name"
    compile_run "tb_$name" "$dir" 0 "$REPO/rtl/$name.sv" "$REPO/tb/tb_$name.sv"
    record "$name" "$dir"
}

run_fir() {
    local kind vec dir
    for kind in canonical order extreme; do
        vec="$(gen_vectors "$kind")"
        dir="$BUILD/fir_engine_$kind"
        mkdir -p "$dir"
        stage_taps "$kind" "$dir"
        cp "$vec/all/s.hex" "$vec/all/f_lo.hex" "$vec/all/f_hi.hex" "$vec/all/count.txt" "$dir/"
        echo "== fir_engine ($kind taps)"
        compile_run tb_fir_engine "$dir" 0 "$REPO/rtl/fir_engine.sv" "$REPO/tb/tb_fir_engine.sv"
        record "fir_engine ($kind taps)" "$dir"
    done
}

run_top() {
    local name="$1" vec dir
    vec="$(gen_vectors canonical)"
    dir="$BUILD/$name"
    mkdir -p "$dir"
    stage_taps canonical "$dir"
    cp "$vec/all/request.hex" "$vec/all/response.hex" "$vec/all/count.txt" "$dir/"
    echo "== $name (LANES=$LANES FIFO_DEPTH=$FIFO_DEPTH)"
    compile_run "tb_$name" "$dir" 1 "${RTL_ALL[@]}" "$REPO/tb/tb_$name.sv"
    record "$name LANES=$LANES" "$dir"
    if [[ "$name" == system ]]; then
        demo_table "$dir" "$vec" || echo "demo table generation failed (see $dir/sim.log)"
    fi
}

demo_table() {
    local dir="$1" vec="$2"
    "$PY" - "$dir/sim.log" "$vec/manifest.json" > "$dir/demo_table.md" <<'PYEOF'
import json, re, sys
log_path, manifest_path = sys.argv[1], sys.argv[2]
cases = json.load(open(manifest_path))["cases"]
names = {"0": "TIE", "1": "LOW", "2": "HIGH"}
rows = {}
pat = re.compile(r"RESULT phase=1 frame=(\d+) fid=(\w+) ch0_low=(\d+) ch0_high=(\d+) ch0_dec=(\d) "
                 r"ch1_low=(\d+) ch1_high=(\d+) ch1_dec=(\d) mismatches=(\d+)")
for line in open(log_path, errors="replace"):
    m = pat.search(line)
    if m:
        rows[int(m.group(1))] = m.groups()
print("| Case | Input | ch0 expected (E_low / E_high / decision) | ch0 observed | ch1 expected | ch1 observed | word mismatches |")
print("|---|---|---|---|---|---|---:|")
total = 0
for i, c in enumerate(cases):
    e, d = c["energy"], c["decision"]
    exp0 = f"{e['ch0']['low']} / {e['ch0']['high']} / {d['ch0']}"
    exp1 = f"{e['ch1']['low']} / {e['ch1']['high']} / {d['ch1']}"
    if i in rows:
        g = rows[i]
        obs0 = f"{g[2]} / {g[3]} / {names.get(g[4], g[4])}"
        obs1 = f"{g[5]} / {g[6]} / {names.get(g[7], g[7])}"
        mism = int(g[8])
    else:
        obs0 = obs1 = "missing"
        mism = 10
    total += mism
    print(f"| {c['name']} | {c['description']} | {exp0} | {obs0} | {exp1} | {obs1} | {mism} |")
print(f"\nTotal word mismatches in the continuous pass: {total} (frames observed: {len(rows)} of {len(cases)})")
PYEOF
    echo "demo table: $dir/demo_table.md"
}

tool_versions
case "$BENCH" in
    stream_fifo|energy_accumulator|axis_input|axis_output) run_unit "$BENCH" ;;
    fir_engine)    run_fir ;;
    vibration_top) run_top vibration_top ;;
    system)        run_top system ;;
    all)
        run_unit stream_fifo
        run_fir
        run_unit energy_accumulator
        run_unit axis_input
        run_unit axis_output
        run_top vibration_top
        run_top system
        ;;
    *) echo "simulate.sh: unknown bench '$BENCH'" >&2; exit 2 ;;
esac

echo
echo "Summary ($SIM, seed $SEED, LANES $LANES, build $BUILD):"
printf '  %s\n' "${RESULTS[@]}" | tee "$BUILD/summary.txt"
exit "$FAILED"
