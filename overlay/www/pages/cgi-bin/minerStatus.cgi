#!/bin/sh
#set -x

echo "Content-Type: application/json"
echo ""

TMP=/tmp/minerStatus.$$
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
JASMINER_API=/usr/bin/jasminer_api
[ -x "$JASMINER_API" ] || JASMINER_API=$(command -v jasminer_api 2>/dev/null)
run_api_json() {
        _mode="$1"
        : > "$TMP"
        [ -n "$JASMINER_API" ] || return 1
        # SHORT ACTIVE WAIT RATHER THAN A GUARD SUBSHELL. A guard
        # "( sleep 3 ; kill ... ) &" costs the THREE SECONDS on every call, even
        # when the API answers in 40 ms: a TERM does not interrupt a running
        # "sleep", the shell handles the signal only after the command (the
        # stock CGI has that flaw). Here we poll every 100 ms, capped at 4 s.
        "$JASMINER_API" -o "$_mode" > "$TMP" 2>/dev/null &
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
        [ -s "$TMP" ]
}
run_api_json groupctrl || true

if [ ! -s "$TMP" ] || ! grep -q summary "$TMP" 2>/dev/null; then
        cat <<'EOF'
{"summary":{"miner":"JASMINER X16-Q","version":"","rt":"0.00 MH/s","avg":"0.00 MH/s","rejectRate":"0.00","network":"disconnected","uptime":0,"dag_time":0,"temp_min":"0","temp_max":"0","machine_sn":"","ctrlboard_sn":"","hashboard_sn":{"sn_0":"","sn_1":"","sn_2":"","sn_3":"","sn_4":""}},"boards":{"fan1":0,"fan2":0,"fan3":0,"fan4":0,"fan_percent1":0,"fan_percent2":0,"fan_percent3":0,"fan_percent4":0,"board_num":0,"board":[]},"pools":{"pool":[{},{},{}]},"hashline":{"hashrate_line":""},"avg_hashline":{"avg_hashrate_line":""},"rejectline":{"reject_rate_line":""}}
EOF
        rm -f "$TMP"
        exit 0
fi

# THE EXTREME TEMPERATURES of the summary, taken again from the chips that
# report one (above 0): a chip without a reading must not drag the minimum
# down. Without any reading, the summary stays as the API gave it.
awk '
	{ line[NR] = $0 }
	END {
		for (i = 1; i <= NR; i++) {
			s = line[i]
			while (match(s, /"asic[0-9]+_temp"[[:space:]]*:[[:space:]]*-?[0-9]+/)) {
				t = substr(s, RSTART, RLENGTH)
				sub(/.*:[[:space:]]*/, "", t)
				t += 0
				if (t > 0) {
					if (n == 0 || t < lo) lo = t
					if (t > hi) hi = t
					n++
				}
				s = substr(s, RSTART + RLENGTH)
			}
		}
		for (i = 1; i <= NR; i++) {
			if (n > 0) {
				sub(/"temp_max"[[:space:]]*:[[:space:]]*-?[0-9]+/, "\"temp_max\": " hi, line[i])
				sub(/"temp_min"[[:space:]]*:[[:space:]]*-?[0-9]+/, "\"temp_min\": " lo, line[i])
			}
			print line[i]
		}
	}' "$TMP"

rm -f "$TMP"