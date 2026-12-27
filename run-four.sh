#!/usr/bin/env bash
# Run from the aqancerl root in Ubuntu. Each group uses the repo's existing make run.
# bash run-four.sh [hello|cpu-tests|riscv-tests|microbench|all]
# To use upstream CI sources for these groups, set KERNELS to a ci checkout.
set -euo pipefail
export YSYX_HOME="$PWD" AM_HOME="$PWD/abstract-machine" NPC_HOME="$PWD/npc"
export NEMU_HOME="$PWD/nemu" NVBOARD_HOME="$PWD/nvboard"
export ARCH=riscv32e-ysyxsoc NVBOARD_ENABLE=0
kernels=${KERNELS:-"$PWD/am-kernels"}
rv=${RISCV_TESTS:-"$PWD/riscv-tests-am"}
[[ -f "$AM_HOME/scripts/$ARCH.mk" && -f "$NPC_HOME/Makefile" ]] || {
    echo "Run from the aqancerl root." >&2
    exit 2
}
logs=$(mktemp -d "${TMPDIR:-/tmp}/aqancerl-XXXXXXXX")
echo "Logs: $logs"
run() {
    local name=$1
    shift
    timeout --kill-after=10s "${TIME_LIMIT:-3600}" "$@" 2>&1 | tee "$logs/$name.log"
    if grep -Eq 'HIT BAD TRAP|\*\*\*FAIL\*\*\*|MicroBench FAIL' "$logs/$name.log"; then
        echo "Test failure in $name" >&2
        return 1
    fi
}
suite() {
    local name=$1 count=$2
    shift 2
    run "$name" "$@"
    python3 - "$logs/$name.log" "$count" <<'PY'
import re, sys
s = re.sub(r'\x1b\[[0-9;]*m', '', open(sys.argv[1], errors='replace').read())
passed = re.findall(r'^\[\s*([\w.-]+)\]\s+PASS\s*$', s, re.M)
n = int(sys.argv[2])
if len(passed) != n or len(set(passed)) != n or s.count('HIT GOOD TRAP') != n:
    sys.exit(f'Expected {n} unique PASS results and good traps, got {len(set(passed))} unique PASS and {s.count("HIT GOOD TRAP")} good traps')
PY
}
hello() {
    local key
    key=$(head -c 5 /dev/urandom | base32)
    run hello make -C "$kernels/kernels/hello" run mainargs="$key"
    grep -Fq 'Hello, AbstractMachine!' "$logs/hello.log"
    grep -Fq "mainargs = '$key'." "$logs/hello.log"
    grep -Fq 'HIT GOOD TRAP' "$logs/hello.log"
}
cpu_tests() {
    suite dummy 1 make -C "$kernels/tests/cpu-tests" run ALL=dummy
    suite cpu-tests 35 make -C "$kernels/tests/cpu-tests" run
}
riscv_tests() {
    if [[ ! -f "$rv/Makefile" ]]; then
        echo "Missing riscv-tests-am. Clone https://github.com/NJU-ProjectN/riscv-tests-am first." >&2
        return 2
    fi
    suite auipc 1 make -C "$rv" run TEST_ISA=i ALL=auipc
    suite riscv-tests 38 make -C "$rv" run TEST_ISA=i
}
microbench() {
    run microbench make -C "$kernels/benchmarks/microbench" run mainargs=test
    grep -Fq 'MicroBench PASS' "$logs/microbench.log"
    grep -Fq 'HIT GOOD TRAP' "$logs/microbench.log"
    if grep -Fq 'Ignored ' "$logs/microbench.log"; then
        echo "Skipped benchmark, check log" >&2
        return 1
    fi
}
case ${1:-all} in
    hello) hello ;;
    cpu-tests) cpu_tests ;;
    riscv-tests) riscv_tests ;;
    microbench) microbench ;;
    all) hello; cpu_tests; riscv_tests; microbench ;;
    *) echo "Choose hello, cpu-tests, riscv-tests, microbench or all" >&2; exit 2 ;;
esac
