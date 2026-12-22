#!/bin/sh
#
# CHANGE OF THE WEB PASSWORD (Admin page): the digest file of the web server.
# The answer says what went wrong. The root password of the system is left as
# it is (the original changed it too, to the same password).

USERFILE=/media/configs/lighttpd-htdigest.user
REALM="JasMiner Configuration"

reply() {
	echo "{\"code\":$1,\"message\":\"$2\"}"
	exit 0
}

# One field of the form, decoded (%XX and +).
field() {
	_v=`printf '%s' "$_input" | tr '&' '\n' | sed -n "s/^$1=//p" | head -n 1`
	printf '%b' "$(printf '%s' "$_v" | sed 's/+/ /g; s/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g')"
}

_input=`cat /dev/stdin`
_old=`field old_pwd`
_new=`field new_pwd`
_confirm=`field new_pwd_confirm`

[ -n "$_old" ] && [ -n "$_new" ] || reply 1 "Enter the current password and the new one."
[ "$_new" = "$_confirm" ] || reply 1 "The two new passwords differ."
if [ ! -f "$USERFILE" ] && [ -f /etc/lighttpd-htdigest.user ]; then
	cp /etc/lighttpd-htdigest.user "$USERFILE"
fi

_hash=`printf 'root:%s:%s' "$REALM" "$_old" | md5sum | cut -b -32`
grep -q "^root:$REALM:$_hash\$" "$USERFILE" 2>/dev/null || reply 1 "The current password is wrong."

_hash=`printf 'root:%s:%s' "$REALM" "$_new" | md5sum | cut -b -32`
if echo "root:$REALM:$_hash" > "$USERFILE.tmp" && mv "$USERFILE.tmp" "$USERFILE"; then
	sync
	reply 0 "ok"
fi
reply 1 "The password file cannot be written."
