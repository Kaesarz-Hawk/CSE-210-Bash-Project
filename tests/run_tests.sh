#!/usr/bin/env bash
# Run every test file in its own process (isolated HOME).  Usage: tests/run_tests.sh
cd "$(dirname "$0")" || exit 1
total_fail=0
for t in test_validation test_core test_storage test_alerts test_network test_security test_process test_dashboard test_reports; do
    bash "$t.sh" 2>&1 | grep -v 'PASS' ; rc=${PIPESTATUS[0]}
    (( rc != 0 )) && total_fail=$(( total_fail + 1 ))
done
echo
if (( total_fail == 0 )); then echo "ALL TEST FILES PASSED"; else echo "$total_fail TEST FILE(S) FAILED"; exit 1; fi
