#!/bin/sh
# Init script of the miner: starts jasminer.elf and its two watchdogs.
#
# Unlike the stock script, there is no encrypted runtime to unpack, no machine
# lock and no binary patch: the binary is built from source and its settings
# live in the code.
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
# THE NAME MATTERS. monitor looks for "jasminer.elf" with "ps | grep", the power
# manager with pidof, and kill_miner below does the same: a binary named
# otherwise escapes them and gets restarted over and over.
DAEMON=/usr/bin/jasminer.elf

NAME=jasminer
DESC="jasminer daemon"
CONFIG=/media/configs/jasminer.json
MINER_LOG=/tmp/jasminer.log
POOL_WD_PID=/tmp/jasminer_pool_watchdog.pid
POOL_WD_LOG=/tmp/jasminer_pool_watchdog.log
POOL_WD_INTERVAL=30
POOL_WD_MAX_API_FAILS=3
POOL_WD_MAX_STAGNANT=12
POOL_WD_GRACE_SECONDS=300
RUN_LOG=/var/log/run.log
EPOCH_WD_PID=/tmp/jasminer_epoch_watchdog.pid
EPOCH_WD_LOG=/tmp/jasminer_epoch_watchdog.log
EPOCH_WD_STAMP=/tmp/jasminer_epoch_watchdog.last
EPOCH_WD_INTERVAL=60
EPOCH_WD_MIN_GAP=1800
EPOCH_WD_PATIENCE=15

# -----------------------------------------------------------------------------
# Functions
#
# apply_timezone                   : sets TZ from the configuration or /etc/TZ.
# ensure_config                    : creates the miner configuration if missing.
# json_*                           : minimal JSON readers.
# pool_watchdog_*, epoch_watchdog_*: the two watchdogs.
# do_start / do_stop / do_restart  : service orchestration.
# -----------------------------------------------------------------------------

# TIMEZONE: the one chosen in the Miner page ("timezone" in the configuration,
# a POSIX TZ string such as CET-1CEST,M3.5.0,M10.5.0/3), else /etc/TZ, else
# the image's default. /etc/TZ carries it to every other program.
apply_timezone() {
  _tz=$(json_string_value timezone)
  [ -n "$_tz" ] || _tz="$(head -n 1 /etc/TZ 2> /dev/null || true)"
  [ -n "$_tz" ] || _tz="CST-8"
  printf "%s\n" "$_tz" > /etc/TZ 2> /dev/null || true
  export TZ="$_tz"
}

set -e
if [ ! -x "$DAEMON" ]; then
  # The stock script exited silently here ("test -x || exit 0"): its blob could
  # legitimately be missing. The binary IS the firmware now: its absence is a
  # failure.
  echo "jasminer: $DAEMON missing or not executable" >&2
  echo "jasminer: $DAEMON missing or not executable" >> "$MINER_LOG" 2>/dev/null || true
  exit 1
fi





ensure_config() {
  if [ ! -f "$CONFIG" ]; then
    if [ -f /etc/jasminer_x16.json.empty ]; then
      cp /etc/jasminer_x16.json.empty "$CONFIG"
    elif [ -f /media/configs/jasminer.json.factory ]; then
      cp /media/configs/jasminer.json.factory "$CONFIG"
    fi
  fi
}
json_string_value() {
  _file="$2"
  [ -z "$_file" ] && _file="$CONFIG"
  grep "\"$1\"" "$_file" 2> /dev/null | head -n 1 | awk -F\" '{print $4}' || true
}
json_number_value() {
  _file="$2"
  [ -z "$_file" ] && _file="$CONFIG"
  grep "\"$1\"" "$_file" 2> /dev/null | head -n 1 | awk -F: '{gsub(/[,[:space:]\"]/,"",$2); print $2}' || true
}
# POOL WATCHDOG: the last resort.
#
# The miner already switches to each group's backup pool by itself, without a
# restart (pool.c, arbitrer_groupe). What is left here: restart the miner when its
# API stops answering or no pool serves work any more. The configuration is never
# touched (rotating the pool addresses here would ignore the two groups and lose
# group 2, the chip assignment and the per-chip voltages).
pool_watchdog_restart() {
  echo "pool-watchdog: restarting the miner (API silent or no work)" >> "$POOL_WD_LOG"
  # do_restart STARTS with kill_pool_watchdog, which reads the pid file and would
  # find OUR pid there: we would kill ourselves before restarting the miner
  # ("kill $$" does stop the script on busybox). Remove the file first; do_start
  # launches a new watchdog.
  rm -f "$POOL_WD_PID"
  do_restart
  exit 0
}
pool_watchdog_get_works() {
  # SUM of the works of ALL pools, not only pool[0]: mining two coins, a dead
  # ETHW pool while ETC goes on would otherwise look like a stall and restart the
  # whole miner. As long as one pool assigned to a chip progresses, so does the
  # total.
  _f="$1"
  grep -o '"works"[[:space:]]*:[[:space:]]*[-0-9][0-9]*' "$_f" 2> /dev/null \
    | sed 's/.*:[[:space:]]*//' | awk '{s+=$1} END {print s+0}'
}
pool_watchdog_get_dag() {
  # The smallest dag_time of the chips: while one of them is still building, the
  # machine is working even if "works" does not move.
  _f="$1"
  grep -o '"dag_time"[[:space:]]*:[[:space:]]*[0-9][0-9]*' "$_f" 2> /dev/null \
    | sed 's/.*:[[:space:]]*//' | sort -n | head -n 1
}
pool_watchdog_get_network() {
  _f="$1"
  grep -o '"network"[[:space:]]*:[[:space:]]*"[^"]*"' "$_f" 2> /dev/null | head -n 1 | sed 's/.*:[[:space:]]*"//; s/"$//'
}
pool_watchdog_api_groupctrl() {
  _tmp="/tmp/jasminer.poolwd.api.$$"
  : > "$_tmp"
  /usr/bin/jasminer_api -o groupctrl > "$_tmp" 2> /dev/null &
  _pid=$!
  (
    sleep 3
    kill -TERM "$_pid" 2> /dev/null || true
    sleep 1
    kill -KILL "$_pid" 2> /dev/null || true
  ) &
  _guard=$!
  wait "$_pid" 2> /dev/null || true
  kill -TERM "$_guard" 2> /dev/null || true
  wait "$_guard" 2> /dev/null || true
  if [ -s "$_tmp" ] && grep -q 'summary' "$_tmp" 2> /dev/null; then
    echo "$_tmp"
    return 0
  fi
  rm -f "$_tmp"
  return 1
}
pool_watchdog_loop() {
  _start_ts=$(date +%s 2> /dev/null)
  [ -n "$_start_ts" ] || _start_ts=0
  _api_fails=0
  _stagnant=0
  _last_works=
  echo "pool-watchdog: started" > "$POOL_WD_LOG"
  while true; do
    sleep "$POOL_WD_INTERVAL"
    # "|| _api_file=" IS NOT DECORATIVE. set -e is on; pool_watchdog_api_groupctrl
    # returns 1 when the API did not answer, the assignment inherits that status,
    # and the loop would die SILENTLY at the first timeout. The "-z" branch below
    # handles the empty value.
    _api_file="$(pool_watchdog_api_groupctrl)" || _api_file=""
    if [ -z "$_api_file" ]; then
      _api_fails=$((_api_fails + 1))
      echo "pool-watchdog: api timeout (${_api_fails}/${POOL_WD_MAX_API_FAILS})" >> "$POOL_WD_LOG"
    else
      _api_fails=0
      _works="$(pool_watchdog_get_works "$_api_file")"
      _network="$(pool_watchdog_get_network "$_api_file")"
      # Read dag_time BEFORE the rm: the guard below needs it, and a grep on a
      # removed file gives nothing -> _dag forced to 100 -> dead guard.
      _dag="$(pool_watchdog_get_dag "$_api_file")"
      rm -f "$_api_file"
      case "$_works" in
        ''|*[!0-9-]*) _works=0 ;;
      esac
      if [ -n "$_last_works" ] && [ "$_works" -le "$_last_works" ]; then
        _stagnant=$((_stagnant + 1))
      else
        _stagnant=0
      fi
      _last_works="$_works"

      # A STARTUP IS NOT A STALL. "works" cannot progress while the DAG is being
      # built, and a startup can outlast the grace period (300 s + 12 x 30 s),
      # all the more when the miner replays the self-test after a failed DAG
      # (core/seed.c). Without this, the watchdog would cut that replay short and
      # restart the miner for nothing.
      case "$_dag" in ''|*[!0-9]*) _dag=100 ;; esac
      if [ "$_dag" -lt 100 ]; then
        _stagnant=0
        echo "pool-watchdog: dag ${_dag}% — startup in progress, watch suspended" >> "$POOL_WD_LOG"
        continue
      fi
      if [ "$_network" != "connected" ] && [ "$_stagnant" -gt 0 ]; then
        echo "pool-watchdog: network=${_network:-unknown} stagnant=${_stagnant}/${POOL_WD_MAX_STAGNANT}" >> "$POOL_WD_LOG"
      fi
    fi

    _now_ts=$(date +%s 2> /dev/null)
    [ -n "$_now_ts" ] || _now_ts=0
    _age=$((_now_ts - _start_ts))
    if [ "$_age" -lt "$POOL_WD_GRACE_SECONDS" ]; then
      continue
    fi

    if [ "$_api_fails" -ge "$POOL_WD_MAX_API_FAILS" ] || [ "$_stagnant" -ge "$POOL_WD_MAX_STAGNANT" ]; then
      pool_watchdog_restart
      _start_ts=$(date +%s 2> /dev/null)
      [ -n "$_start_ts" ] || _start_ts=0
      _api_fails=0
      _stagnant=0
      _last_works=
    fi
  done
}
kill_pool_watchdog() {
  if [ -f "$POOL_WD_PID" ]; then
    _p=$(cat "$POOL_WD_PID" 2> /dev/null)
    [ -n "$_p" ] && kill "$_p" > /dev/null 2>&1 || true
    rm -f "$POOL_WD_PID"
  fi
}
start_pool_watchdog() {
  # Always on, whatever the number of pools.
  kill_pool_watchdog
  pool_watchdog_loop > /dev/null 2>&1 &
  echo $! > "$POOL_WD_PID"
}
# ======================================================================
# EPOCH WATCHDOG: restart the miner when the chips' DAG is stale.
#
# After an epoch change the processor checks the nonces against the new epoch:
# chips still hashing against the old DAG get everything rejected. The miner
# rebuilds the DAG in place, chip by chip (dag_calc.c); this watchdog is the
# safety net when that rebuild fails or never starts. A restart costs a few
# minutes, a stale DAG all the production until the next restart.
#
# DETECTION. An "epoch N -> M" line AFTER the last "axi init done" means the
# epoch moved WHILE MINING. A normal startup does not write that line (it logs
# "cache: slot N = block ..." then "cache: epoch M ready"), so the trigger
# cannot feed itself: a restart moves the anchor and clears the condition.
# ======================================================================
epoch_watchdog_loop() {
  echo "epoch-watchdog: started" > "$EPOCH_WD_LOG"
  _attente=0
  while :; do
    sleep "$EPOCH_WD_INTERVAL"
    [ -f "$RUN_LOG" ] || continue

    _anc=$(grep -n "axi init done" "$RUN_LOG" 2> /dev/null | tail -n 1 | cut -d: -f1)
    case "$_anc" in ''|*[!0-9]*) continue ;; esac

    # THE STARTUP MUST BE OVER: never restart a machine in the middle of the DAG
    # fill.
    tail -n +"$_anc" "$RUN_LOG" 2> /dev/null | grep -q "calc dag OK" || continue

    # The miner rebuilds the DAG IN PLACE, per chip and per coin, as the stock
    # firmware's seed_update_operation does (seed_switch >= 2): an epoch change
    # alone does not justify a restart. Three outcomes after "epoch N -> M":
    #   "dag epoch: rebuild done"  -> nothing to do
    #   "dag epoch: FAILED ..."    -> restart
    #   nothing for EPOCH_WD_PATIENCE minutes -> restart as well: the rebuild
    #        thread may not have started at all.
    # The rebuild takes 2 to 6 minutes; 15 leaves a wide margin.
    _chg=$(tail -n +"$_anc" "$RUN_LOG" 2> /dev/null | grep -nE "epoch [0-9]+ -> [0-9]+" | tail -n 1)
    if [ -z "$_chg" ]; then
      _attente=0
      continue
    fi
    _rel=${_chg%%:*}
    case "$_rel" in ''|*[!0-9]*) continue ;; esac
    # Both forms: binaries older than the translation of their messages write
    # the French ones.
    if tail -n +"$_anc" "$RUN_LOG" 2> /dev/null | tail -n +"$_rel" \
         | grep -qE "dag epoch: rebuild done|dag epoque: reconstruction terminee"; then
      _attente=0
      continue
    fi
    _attente=$((_attente + 1))
    if tail -n +"$_anc" "$RUN_LOG" 2> /dev/null | tail -n +"$_rel" \
         | grep -qE "dag epoch: FAILED|dag epoque: ECHEC"; then
      _pourquoi="the in-place rebuild FAILED"
    elif [ "$_attente" -ge "$EPOCH_WD_PATIENCE" ]; then
      _pourquoi="no in-place rebuild after ${_attente} min"
    else
      continue
    fi

    # Anti-burst net: never two epoch restarts close together, whatever happens.
    # The detection clears itself; this only matters if one of the assumptions
    # above ever proves wrong.
    _now=$(date +%s 2> /dev/null); case "$_now" in ''|*[!0-9]*) _now=0 ;; esac
    _last=$(cat "$EPOCH_WD_STAMP" 2> /dev/null); case "$_last" in ''|*[!0-9]*) _last=0 ;; esac
    if [ "$_last" -gt 0 ] && [ "$_now" -gt 0 ] && [ $((_now - _last)) -lt "$EPOCH_WD_MIN_GAP" ]; then
      echo "$(date): epoch changed but the last restart was $((_now - _last))s ago (< ${EPOCH_WD_MIN_GAP}s), skipped" >> "$EPOCH_WD_LOG"
      continue
    fi
    echo "$_now" > "$EPOCH_WD_STAMP"

    _msg="epoch-watchdog: ${_pourquoi} — the chips' DAG is stale and everything is rejected. Restarting to rebuild it. Trigger:${_chg}"
    echo "$(date): $_msg" >> "$EPOCH_WD_LOG"
    # And in the miner's log, where one looks for why the machine restarted.
    echo " [$(date '+%Y-%m-%d %H:%M:%S')] $_msg" >> "$RUN_LOG"

    # do_restart STARTS with kill_epoch_watchdog, which would read OUR pid and
    # kill us before the miner is back. Same answer as the pool watchdog: remove
    # the file first; do_restart starts a new watchdog.
    rm -f "$EPOCH_WD_PID"
    do_restart
    exit 0
  done
}
kill_epoch_watchdog() {
  if [ -f "$EPOCH_WD_PID" ]; then
    _p=$(cat "$EPOCH_WD_PID" 2> /dev/null)
    [ -n "$_p" ] && kill "$_p" > /dev/null 2>&1 || true
    rm -f "$EPOCH_WD_PID"
  fi
}
start_epoch_watchdog() {
  kill_epoch_watchdog
  epoch_watchdog_loop > /dev/null 2>&1 &
  echo $! > "$EPOCH_WD_PID"
}

api_probe_once() {
  _tmp=/tmp/jasminer.api_probe.$$
  : > "$_tmp"
  /usr/bin/jasminer_api -o summary > "$_tmp" 2> /dev/null &
  _pid=$!
  (
    sleep 3
    kill -TERM "$_pid" 2> /dev/null || true
    sleep 1
    kill -KILL "$_pid" 2> /dev/null || true
  ) &
  _guard=$!
  wait "$_pid" 2> /dev/null || true
  kill -TERM "$_guard" 2> /dev/null || true
  wait "$_guard" 2> /dev/null || true
  if [ -s "$_tmp" ]; then
    echo "jasminer: api probe ok ($(wc -c < "$_tmp") bytes)" >> "$MINER_LOG"
    rm -f "$_tmp"
    return 0
  fi
  echo "jasminer: api probe failed (empty reply)" >> "$MINER_LOG"
  rm -f "$_tmp"
  return 1
}
start_miner() {
  apply_timezone
  PARAMS="-c $CONFIG"
  echo PARAMS = $PARAMS
  set +e
  start-stop-daemon -b -S -x $DAEMON -- $PARAMS >> "$MINER_LOG" 2>&1
  _rc=$?
  set -e
  echo "jasminer: start miner rc=${_rc} config=${CONFIG}" >> "$MINER_LOG"
  return "$_rc"
}
# PLAIN KILL -9, like the stock firmware (do_stop = "killall -9 jasminer").
#
# A SIGTERM first does harm: the binary catches it and powers the chips down one
# by one under the bus lock, and the kill -9 that follows interrupts that
# shutdown halfway, leaving the chips in a state the next startup does not
# recover from (the machine froze on every settings save). A kill -9, even in
# the middle of the DAG fill, is recovered by the FPGA reset of the next startup,
# as with the stock firmware, which never stops "cleanly".
kill_miner() {
  for _p in $(pidof jasminer.elf 2> /dev/null) $(pidof jasminer 2> /dev/null); do
    kill -9 "$_p" > /dev/null 2>&1 || true
  done
  killall -9 jasminer.elf > /dev/null 2>&1 || true
  killall -9 jasminer > /dev/null 2>&1 || true
}
do_start() {
  sleep 2
  ensure_config
  kill_pool_watchdog
  kill_epoch_watchdog
  kill_miner
  start_miner
  start_pool_watchdog
  start_epoch_watchdog
}
do_stop() {
  kill_pool_watchdog
  kill_epoch_watchdog
  kill_miner
}
do_restart() {
  kill_pool_watchdog
  kill_epoch_watchdog
  ensure_config
  kill_miner
  kill_miner
  sleep 1
  start_miner
  start_pool_watchdog
  start_epoch_watchdog
}
# ======================================================================
# ONE INIT SCRIPT AT A TIME.
#
# monitor (which restarts the miner within 20 s once it no longer sees it), the
# settings CGI and a manual intervention can launch several "jasminer.sh" at
# once. Two overlapping hardware startups freeze the ARM core (mains power cut
# needed). The stock script had a lock for that reason; this one keeps it.
#
# mkdir is atomic on this file system: the only locking primitive available
# here (no flock in busybox). A lock whose owner died is taken over after a
# check, otherwise a crash would block every later restart.
#
# set_pools.cgi already removes /tmp/jasminer.init.lock before restarting: the
# name stays compatible with it.
# ======================================================================
JAS_LOCK=/tmp/jasminer.init.lock

jas_prendre_verrou() {
  # TRYLOCK, NOT WAIT-LOCK: that is what avoids a CASCADE of restarts.
  #
  # A lock that waits and then runs anyway SERIALIZES the restarts: each pending
  # restart kills the miner the previous one just started (do_restart kills
  # BEFORE starting), monitor (ps | grep jasminer.elf every 20 s) no longer sees
  # it and fires again -> cascade. Concurrent restarts converge instead when the
  # redundant one gives up, since start-stop-daemon -S starts only ONE miner.
  #
  # So if a restart is ALREADY running (lock held by a LIVE process), this one
  # exits at once and the miner comes back through the running restart. An
  # ORPHAN lock (dead owner) is taken over.
  if ! mkdir "$JAS_LOCK" 2>/dev/null; then
    _autre=$(cat "$JAS_LOCK/pid" 2>/dev/null || true)
    if [ -n "$_autre" ] && [ -d "/proc/$_autre" ]; then
      echo "jasminer: restart already running (pid $_autre), not stacking" >&2
      exit 0
    fi
    rm -rf "$JAS_LOCK" 2>/dev/null || true      # owner gone
    mkdir "$JAS_LOCK" 2>/dev/null || exit 0     # someone took it first
  fi
  echo "$$" > "$JAS_LOCK/pid" 2>/dev/null || true
  trap 'rm -rf "$JAS_LOCK" 2>/dev/null || true' EXIT INT TERM
}

# "stop" does NOT take the lock: a stop must always go through, even while a
# restart runs (otherwise a requested stop would be silently ignored).
case "$1" in
  start|restart|force-reload) jas_prendre_verrou ;;
esac

case "$1" in
  start)
    echo -n "Starting $DESC: "
    do_start
    echo "$NAME."
    ;;
  stop)
    echo -n "Stopping $DESC: "
    do_stop
    echo "$NAME."
    ;;
  restart | force-reload)
    echo -n "Restarting $DESC: "
    do_restart
    echo "$NAME."
    ;;
  api-probe)
    api_probe_once
    ;;
  *)
    N=/etc/init.d/$NAME
    echo "Usage: $N {start|stop|restart|force-reload|api-probe}" >&2
    exit 1
    ;;
esac
exit 0
