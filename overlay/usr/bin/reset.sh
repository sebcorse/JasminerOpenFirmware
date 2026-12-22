#!/bin/sh
#
# RESET OF THE SETTINGS (Reset page, upgrade without "Keep Settings", short
# press on the reset button): everything in /media/configs goes, hidden files
# and repair data included, except the MAC address when $1 is not 0. The
# configuration starts again from our default (/etc/jasminer_x16.json.empty)
# and the machine reboots; the web password comes back from /etc at boot
# (jas_env_init.sh).

keep_mac=${1:-0}

echo "starting reset"
killall -9 monitor
/etc/init.d/jasminer.sh stop
/etc/init.d/ip_reporter.sh stop
/etc/init.d/write_num.sh stop

#normal led
echo 1 > /sys/class/gpio/gpio938/value
#fault led
echo 1 > /sys/class/gpio/gpio939/value

cd /media/configs/ || exit 1
for f in $(ls -A); do
	[ "$keep_mac" -ne 0 ] && [ "$f" = jasmac.txt ] && continue
	rm -rf -- "$f"
done
cp /etc/jasminer_x16.json.empty /media/configs/jasminer.json

sync

echo "reset complete, rebooting"

reboot -f &
