#!/bin/sh
# THE LIVE ASSIGNMENT OF THE CHIPS TO THE POOLS.
#
# The "groups" command of our API returns each chip's group ("asic_pool_group",
# ETC switch included) and the active rank of each group ("active"): the home
# page builds the "Asic" column of its Pools table from it. Same short wait as
# minerStatus_all.cgi: polled every 100 ms, capped at 4 s. "{}" if the API does
# not answer.

echo "Content-Type: application/json"
echo ""

TMP=/tmp/groups.$$
/usr/bin/jasminer_api -o groups > "$TMP" 2>/dev/null &
_api_pid=$!
_n=0
while kill -0 "$_api_pid" 2>/dev/null; do
	_n=$((_n + 1))
	if [ "$_n" -gt 40 ]; then
		kill -KILL "$_api_pid" 2>/dev/null || true
		break
	fi
	sleep 0.1
done
wait "$_api_pid" 2>/dev/null || true
if grep -q asic_pool_group "$TMP" 2>/dev/null; then
	cat "$TMP"
else
	echo "{}"
fi
rm -f "$TMP"
