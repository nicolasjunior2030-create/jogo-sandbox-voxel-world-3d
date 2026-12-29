#!/bin/bash
# Two-process multiplayer test on this machine (host + client over ENet/UDP
# on 127.0.0.1). It exercises the real network stack, but it is NOT a test
# between two physical devices.
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
timeout 300 $GODOT --headless --path . res://tests/runner.tscn -- --test=res://tests/mp_host.gd > /tmp/vw_mp_host.log 2>&1 &
HOST=$!
sleep 2
timeout 300 $GODOT --headless --path . res://tests/runner.tscn -- --test=res://tests/mp_client.gd > /tmp/vw_mp_client.log 2>&1
CLIENT=$?
wait $HOST
HOSTRC=$?
grep -E "PASS|FAIL|RUNNER|SCRIPT ERROR|at: " /tmp/vw_mp_host.log
grep -E "PASS|FAIL|RUNNER|SCRIPT ERROR|at: " /tmp/vw_mp_client.log
echo "host exit $HOSTRC, client exit $CLIENT"
[ $HOSTRC -eq 0 ] && [ $CLIENT -eq 0 ]
