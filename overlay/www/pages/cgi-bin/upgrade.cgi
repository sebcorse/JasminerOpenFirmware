#!/bin/sh

# POST upload format:
# Content-Disposition: form-data; name="file1"; filename="..."^M
# Content-Type: application/octet-stream^M
# file contents
# file contents
# file contents

file=/tmp/$$

status=0
_result="raw"
UPGRADE_LOG=/tmp/upgrade_log
UPGRADE_TRACE=/tmp/upgrade_trace.log
UPGRADE_RUNME_LOG=/tmp/upgrade_runme.log

log_trace() {
	echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$UPGRADE_TRACE"
}

# trap atexit 0

# atexit() {
#	rm -rf $file
#	sync
#	echo $_result
# }

CR=`printf '\r'`
IFS="$CR"
read -r delim_line
IFS=""

while read -r line; do
	test x"$line" = x"" && break
	test x"$line" = x"$CR" && break
done

update_firmware() {
	: > "$UPGRADE_LOG"
	: > "$UPGRADE_TRACE"
	: > "$UPGRADE_RUNME_LOG"
	log_trace "upgrade start"
	mkdir -p "$file" || {
		echo "mkdir temp dir failed" > "$UPGRADE_LOG"
		log_trace "mkdir failed: $file"
		echo "$(cat "$UPGRADE_LOG")"
		return 0
	}
	cd "$file" || {
		echo "cd temp dir failed" > "$UPGRADE_LOG"
		log_trace "cd failed: $file"
		echo "$(cat "$UPGRADE_LOG")"
		return 0
	}
	cat >> firmware.tar.gz || {
		echo "upload read failed" > "$UPGRADE_LOG"
		log_trace "cat upload body failed"
		echo "$(cat "$UPGRADE_LOG")"
		return 0
	}
	log_trace "upload saved: $(wc -c < firmware.tar.gz 2>/dev/null) bytes"
	# When upload is multipart/form-data, stdin includes closing boundary bytes
	# after the binary payload. Trim that footer so tar sees a clean gzip stream.
	_suffix_file="/tmp/upgrade_suffix.$$"
	_tail_file="/tmp/upgrade_tail.$$"
	printf '\r\n%s--\r\n' "$delim_line" > "$_suffix_file"
	_suffix_len=`wc -c < "$_suffix_file" | awk '{print $1}'`
	_fw_size=`wc -c < firmware.tar.gz | awk '{print $1}'`
	if [ -n "$_suffix_len" ] && [ -n "$_fw_size" ] && [ "$_fw_size" -gt "$_suffix_len" ]; then
		tail -c "$_suffix_len" firmware.tar.gz > "$_tail_file"
		_tail_md5=`md5sum "$_tail_file" | awk '{print $1}'`
		_suffix_md5=`md5sum "$_suffix_file" | awk '{print $1}'`
		if [ "x$_tail_md5" = "x$_suffix_md5" ]; then
			_payload_size=$(( _fw_size - _suffix_len ))
			# Trim payload exactly. Avoid byte-by-byte dd which is very slow on BusyBox.
			head -c "$_payload_size" firmware.tar.gz > firmware.tar.gz.clean 2>/dev/null || {
				cp -f firmware.tar.gz firmware.tar.gz.clean 2>/dev/null || dd if=firmware.tar.gz of=firmware.tar.gz.clean bs=65536 2>/dev/null || true
				truncate -s "$_payload_size" firmware.tar.gz.clean 2>/dev/null || \
					dd if=firmware.tar.gz of=firmware.tar.gz.clean bs="$_payload_size" count=1 2>/dev/null || true
			}
			if [ -f firmware.tar.gz.clean ]; then
				mv -f firmware.tar.gz.clean firmware.tar.gz
				log_trace "multipart suffix trimmed: payload=$_payload_size"
			fi
		fi
	fi
	rm -f "$_suffix_file" "$_tail_file" firmware.tar.gz.clean
	# THE ARCHIVE MUST STAY IN THE TEMPORARY DIRECTORY: an entry with an
	# absolute path or a ".." gets it refused before anything is extracted.
	tar_ok=0
	if tar -tzf firmware.tar.gz | grep -q -E '^/|(^|/)\.\.(/|$)'; then
		echo "tar firmware failed" > "$UPGRADE_LOG"
		log_trace "archive refused: absolute path or .."
	elif tar -zxf firmware.tar.gz > /dev/null; then
		tar_ok=1
		log_trace "tar extract ok"
	else
		echo "tar firmware failed" > "$UPGRADE_LOG"
		log_trace "tar extract failed"
	fi
	if [ "$tar_ok" -eq 1 ];then
		if [ -f runme.sh ]; then
			log_trace "runme.sh found, start flashing"
			sh runme.sh ./ > "$UPGRADE_RUNME_LOG" 2>&1
			_runme_rc=$?
			if [ "$_runme_rc" -eq 0 ];then
				#			echo "{\"code\":0}" > /tmp/upgrade_log
				#			echo ok > /tmp/upgrade_log
				echo ok > "$UPGRADE_LOG"
				log_trace "runme.sh success"
			else
				#			echo "flash nand failed" > /tmp/upgrade_log
				echo "flash nand failed (rc=$_runme_rc)" > "$UPGRADE_LOG"
				log_trace "runme.sh failed rc=$_runme_rc"
				#			echo "{\"code\":-1, \"msg\":\"flash nand failed\"}" > /tmp/upgrade_log
			fi
		else
			#		echo "{\"code\":-1, \"msg\":\"not find runme.sh\"}" > /tmp/upgrade_log
			#		echo "not find runme.sh" > /tmp/upgrade_log
			echo "not find runme.sh" > "$UPGRADE_LOG"
			log_trace "runme.sh missing after extraction"
		fi
	fi

	if [ ! -s "$UPGRADE_LOG" ]; then
		echo "upgrade failed (unknown)" > "$UPGRADE_LOG"
		log_trace "upgrade finished without explicit result"
	fi
	rm -rf "$file"
	_result=`cat "$UPGRADE_LOG"`
	log_trace "upgrade result: $_result"
	sync
	echo $_result
}

update_firmware
