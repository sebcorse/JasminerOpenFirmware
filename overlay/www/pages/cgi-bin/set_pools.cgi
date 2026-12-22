#!/bin/sh
#set -x
#
# THE SETTINGS OF THE MINER PAGE (pools.html), written to jasminer.json, the
# file the miner reads, then a restart of the miner.
#
# A field left empty or invalid keeps the value saved in the file; without
# one, the firmware's default is written.

_timezone=
_pool1url=
_pool1user=
_pool1pw=
_pool2url=
_pool2user=
_pool2pw=
_pool3url=
_pool3user=
_pool3pw=
_pool4url=
_pool4user=
_pool4pw=
_asic_pool_group=
_etc_switch_threshold=
_work_pattern=
_asic_enabled_mask=
_asic0_freq=
_asic1_freq=
_asic2_freq=
_asic0_rail0=
_asic1_rail0=
_asic2_rail0=
_memory_bank_accept=
_cache_server=
_cache_server_sent=

_input=`cat /dev/stdin`
_tmp=${_input//&/ }
for _var in ${_tmp}
do
	_var=${_var//+/ }
	_var=${_var//%23/#}
	_var=${_var//%24/$}
	_var=${_var//%25/%}
	_var=${_var//%26/&}
	_var=${_var//%2C/,}
	_var=${_var//%2B/+}
	_var=${_var//%3A/:}
	_var=${_var//%3B/;}
	_var=${_var//%3C/<}
	_var=${_var//%3D/=}
	_var=${_var//%3E/>}
	_var=${_var//%3F/?}
	_var=${_var//%40/@}
	_var=${_var//%5B/[}
	_var=${_var//%5D/]}
	_var=${_var//%5E/^}
	_var=${_var//%7B/\{}
	_var=${_var//%7C/|}
	_var=${_var//%7D/\}}
	_var=${_var//%2F/\/}
	_var=${_var//%20/ }
	_var=${_var//%22/\"}
	_var=${_var//%2E/.}
	_key=${_var%%=*}
	_value=${_var#*=}
	case ${_key} in
		timezone) _timezone=${_value} ;;
		pool1url) _pool1url=${_value} ;;
		pool1user) _pool1user=${_value} ;;
		pool1pw) _pool1pw=${_value} ;;
		pool2url) _pool2url=${_value} ;;
		pool2user) _pool2user=${_value} ;;
		pool2pw) _pool2pw=${_value} ;;
		pool3url) _pool3url=${_value} ;;
		pool3user) _pool3user=${_value} ;;
		pool3pw) _pool3pw=${_value} ;;
		pool4url) _pool4url=${_value} ;;
		pool4user) _pool4user=${_value} ;;
		pool4pw) _pool4pw=${_value} ;;
		asic_pool_group) _asic_pool_group=${_value} ;;
		etc_switch_threshold) _etc_switch_threshold=${_value} ;;
		work_pattern) _work_pattern=${_value} ;;
		asic_enabled_mask) _asic_enabled_mask=${_value} ;;
		asic0_freq) _asic0_freq=${_value} ;;
		asic1_freq) _asic1_freq=${_value} ;;
		asic2_freq) _asic2_freq=${_value} ;;
		asic0_rail0) _asic0_rail0=${_value} ;;
		asic1_rail0) _asic1_rail0=${_value} ;;
		asic2_rail0) _asic2_rail0=${_value} ;;
		memory_bank_accept) _memory_bank_accept=${_value} ;;
		cache_server) _cache_server=${_value} ; _cache_server_sent=1 ;;
	esac
done

_config=/media/configs/jasminer.json
mkdir -p /media/configs
if [ ! -f "${_config}" ]; then
	if [ -f /etc/jasminer_x16.json.empty ]; then
		cp /etc/jasminer_x16.json.empty "${_config}"
	elif [ -f /media/configs/jasminer.json.factory ]; then
		cp /media/configs/jasminer.json.factory "${_config}"
	fi
fi

# The value saved for a key (one key per line, as this script writes them).
saved_string() {
	grep "\"$1\"" "${_config}" 2>/dev/null | head -n 1 | awk -F\" '{print $4}'
}
saved_number() {
	grep "\"$1\"" "${_config}" 2>/dev/null | head -n 1 | awk -F: '{gsub(/[,[:space:]\"]/,"",$2); print $2}'
}

# An integer within [min, max], otherwise nothing.
in_range() {
	case "$1" in
		""|*[!0-9]*) return ;;
	esac
	[ "$1" -ge "$2" ] && [ "$1" -le "$3" ] && echo "$1"
}

# TIMEZONE: a POSIX TZ string (CET-1CEST,M3.5.0,M10.5.0/3...), applied at once
# through /etc/TZ; jasminer.sh and the boot scripts apply it from the file.
# "default" removes it from the file and puts the image's default back.
_tz="CST-8"
_tz_default=
case "${_timezone}" in
	default) _timezone= ; _tz_default=1 ;;
	""|*[!A-Za-z0-9,.:/+\<\>-]*) _timezone=`saved_string timezone` ;;
esac
case "${_timezone}" in
	""|*[!A-Za-z0-9,.:/+\<\>-]*) _timezone= ;;
esac
[ ${#_timezone} -le 64 ] || _timezone=

case "${_asic_pool_group}" in
	[01],[01],[01]) ;;
	*) _asic_pool_group=`saved_string asic_pool_group` ;;
esac
case "${_asic_pool_group}" in
	[01],[01],[01]) ;;
	*) _asic_pool_group="0,0,0" ;;
esac

# ETC SWITCH THRESHOLD: expected error rate, in %, from which a chip whose
# memory cannot hold the whole ETHW DAG moves to ETC (dag_calc.c). Integer from
# 0 to 100, 70 by default.
_v=`in_range "${_etc_switch_threshold}" 0 100`
[ -n "${_v}" ] || _v=$(in_range "$(saved_number etc_switch_threshold)" 0 100)
_etc_switch_threshold=${_v:-70}

# MEMORY TEST ACCEPTANCE (dft_short_test.c): "tolerant" keeps the banks left
# with a few imperfect rows after repair (way >= 2, the default), "original"
# only the perfect ones.
case "${_memory_bank_accept}" in
	tolerant|original) ;;
	*) _memory_bank_accept=`saved_string memory_bank_accept` ;;
esac
case "${_memory_bank_accept}" in
	tolerant|original) ;;
	*) _memory_bank_accept=tolerant ;;
esac

# CACHE SERVER (http_simple.c): the address of an ethash cache server,
# [http://]host[:port][/path]. Sent empty: none, the miner computes the cache.
# Not sent, or invalid: the saved value stays.
case "${_cache_server}" in
	"") [ -n "${_cache_server_sent}" ] || _cache_server=`saved_string cache_server` ;;
	*[!A-Za-z0-9.:/_-]*) _cache_server=`saved_string cache_server` ;;
esac
case "${_cache_server}" in
	*[!A-Za-z0-9.:/_-]*) _cache_server= ;;
esac
[ ${#_cache_server} -le 128 ] || _cache_server=

# THE CBSC VETO PER ALU (crossbar.c): not shown in the page, kept as saved.
_memory_cbsc_alu_veto=`saved_string memory_cbsc_alu_veto`
case "${_memory_cbsc_alu_veto}" in
	stock|gate) ;;
	*) _memory_cbsc_alu_veto=stock ;;
esac
_memory_cbsc_alu_veto_min=$(in_range "$(saved_number memory_cbsc_alu_veto_min)" 0 4080)
_memory_cbsc_alu_veto_min=${_memory_cbsc_alu_veto_min:-3840}

# WORK PATTERN, 1 to 4 (Efficiency, Balance, Performance, Performance Ultra):
# the firmware keeps one repair directory per pattern (/media/configs/<n>,
# named by work_pattern.conf). The page sends the pattern of the chosen preset,
# or for custom settings the one whose frequency all the active chips share,
# Balance otherwise.
_v=`in_range "${_work_pattern}" 1 4`
[ -n "${_v}" ] || _v=$(in_range "$(saved_number work_pattern)" 1 4)
_work_pattern=${_v:-2}

# ACTIVE CHIPS: one bit per chip, never none.
_v=`in_range "${_asic_enabled_mask}" 1 7`
[ -n "${_v}" ] || _v=$(in_range "$(saved_number asic_enabled_mask)" 1 7)
_asic_enabled_mask=${_v:-7}

# THE CLOCK AND CORE VOLTAGE OF THE WORK MODE, for a chip that has neither a
# field nor a saved value of its own (same presets as the page and the
# firmware).
case "${_work_pattern}" in
	1) _mode_freq=500; _mode_rail=800 ;;
	3) _mode_freq=520; _mode_rail=880 ;;
	4) _mode_freq=540; _mode_rail=900 ;;
	*) _mode_freq=510; _mode_rail=860 ;;
esac

# ONE FREQUENCY AND ONE CORE VOLTAGE PER CHIP: asicN_freq (300 to 550 MHz) and
# asicN_rail0 (800 to 900 mV), each chip having its own regulator. "freq" gets
# the lowest frequency of the active chips and "asic_rail0" the highest
# voltage: a firmware that only knows the global values stays safe for every
# chip. asic_rail1 and asic_rail2 are other rails, shared, kept as saved.
_freq=
_rail0=
for _i in 0 1 2
do
	eval _f=\${_asic${_i}_freq}
	_v=`in_range "${_f}" 300 550`
	[ -n "${_v}" ] || _v=$(in_range "$(saved_number asic${_i}_freq)" 300 550)
	_v=${_v:-$_mode_freq}
	eval _asic${_i}_freq=${_v}
	if [ $(( _asic_enabled_mask >> _i & 1 )) -eq 1 ]; then
		if [ -z "${_freq}" ] || [ "${_v}" -lt "${_freq}" ]; then _freq=${_v}; fi
	fi
	eval _r=\${_asic${_i}_rail0}
	_v=`in_range "${_r}" 800 900`
	[ -n "${_v}" ] || _v=$(in_range "$(saved_number asic${_i}_rail0)" 800 900)
	_v=${_v:-$_mode_rail}
	eval _asic${_i}_rail0=${_v}
	if [ -z "${_rail0}" ] || [ "${_v}" -gt "${_rail0}" ]; then _rail0=${_v}; fi
done
_rail1=$(in_range "$(saved_number asic_rail1)" 900 1150)
_rail2=$(in_range "$(saved_number asic_rail2)" 1100 1500)
_rail1=${_rail1:-1150}
_rail2=${_rail2:-1500}

touch /media/configs/factory.conf
_out="${_config}.tmp"
{
	echo "{"
	# TWO ARRAYS, ONE PER GROUP: "pools" serves group 1, "pools2" group 2, each
	# with rank 0 main and rank 1 backup. The miner keeps the four connections
	# open: switching to a backup costs neither a connection nor a restart.
	echo "\"pools\" : ["
	echo "{"
	echo "\"url\" : \"${_pool1url}\","
	echo "\"user\" : \"${_pool1user}\","
	echo "\"pass\" : \"${_pool1pw}\""
	echo "},"
	echo "{"
	echo "\"url\" : \"${_pool2url}\","
	echo "\"user\" : \"${_pool2user}\","
	echo "\"pass\" : \"${_pool2pw}\""
	echo "}"
	echo "],"
	echo "\"pools2\" : ["
	echo "{"
	echo "\"url\" : \"${_pool3url}\","
	echo "\"user\" : \"${_pool3user}\","
	echo "\"pass\" : \"${_pool3pw}\""
	echo "},"
	echo "{"
	echo "\"url\" : \"${_pool4url}\","
	echo "\"user\" : \"${_pool4user}\","
	echo "\"pass\" : \"${_pool4pw}\""
	echo "}"
	echo "],"
	[ -n "${_timezone}" ] && echo "\"timezone\" : \"${_timezone}\","
	echo "\"asic_pool_group\" : \"${_asic_pool_group}\","
	echo "\"etc_switch_threshold\" : ${_etc_switch_threshold},"
	echo "\"work_pattern\" : ${_work_pattern},"
	echo "\"asic_enabled_mask\" : ${_asic_enabled_mask},"
	echo "\"freq\" : ${_freq:-$_mode_freq},"
	echo "\"asic0_freq\" : ${_asic0_freq},"
	echo "\"asic1_freq\" : ${_asic1_freq},"
	echo "\"asic2_freq\" : ${_asic2_freq},"
	echo "\"asic_rail0\" : ${_rail0},"
	echo "\"asic_rail1\" : ${_rail1},"
	echo "\"asic_rail2\" : ${_rail2},"
	echo "\"asic0_rail0\" : ${_asic0_rail0},"
	echo "\"asic1_rail0\" : ${_asic1_rail0},"
	echo "\"asic2_rail0\" : ${_asic2_rail0},"
	echo "\"memory_bank_accept\" : \"${_memory_bank_accept}\","
	[ -n "${_cache_server}" ] && echo "\"cache_server\" : \"${_cache_server}\","
	echo "\"memory_cbsc_alu_veto\" : \"${_memory_cbsc_alu_veto}\","
	echo "\"memory_cbsc_alu_veto_min\" : ${_memory_cbsc_alu_veto_min}"
	echo "}"
} > "${_out}"
mv "${_out}" "${_config}"
echo "${_work_pattern}" > /media/configs/work_pattern.conf
echo "${_asic_enabled_mask}" > /media/configs/asic_enabled_mask.conf
[ -d "/media/configs/${_work_pattern}" ] || mkdir -p "/media/configs/${_work_pattern}"
if [ -n "${_timezone}" ]; then
	echo "${_timezone}" > /etc/TZ
elif [ -n "${_tz_default}" ]; then
	echo "${_tz}" > /etc/TZ
fi
sync

# RESTART THE MINER, after the answer, so that it reads the new file.
#
# One waiter at a time: a save made meanwhile only raises the flag, and the
# waiter restarts once more. It first lets a restart already running (the lock
# of jasminer.sh) finish: the last start must read the last configuration.
_flag=/tmp/jasminer.web-restart.pending
_waiter=/tmp/jasminer.web-restart.lock
touch "${_flag}"
if ! mkdir "${_waiter}" 2>/dev/null; then
	_pid=`cat "${_waiter}/pid" 2>/dev/null`
	if [ -z "${_pid}" ] || [ ! -d "/proc/${_pid}" ]; then
		rm -rf "${_waiter}"
		mkdir "${_waiter}" 2>/dev/null || _waiter=
	else
		_waiter=
	fi
fi
if [ -n "${_waiter}" ]; then
	(
		trap 'rm -rf /tmp/jasminer.web-restart.lock' EXIT INT TERM
		sleep 1
		while [ -f "${_flag}" ]
		do
			rm -f "${_flag}"
			_n=0
			while [ -d /tmp/jasminer.init.lock ] && [ "${_n}" -lt 120 ]
			do
				_p=`cat /tmp/jasminer.init.lock/pid 2>/dev/null`
				[ -n "${_p}" ] && [ -d "/proc/${_p}" ] || break
				sleep 1
				_n=$(( _n + 1 ))
			done
			/etc/init.d/jasminer.sh restart
			sleep 1
		done
	) >/dev/null 2>&1 </dev/null &
	echo $! > "${_waiter}/pid"
fi

echo "Content-Type: application/json"
echo ""
echo "{\"code\":0,\"msg\":\"success\"}"
exit 0
