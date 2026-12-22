#!/bin/sh

hostname=JasMiner
hostname $hostname
echo $hostname > /etc/hostname

# TIMEZONE: the one chosen in the Miner page ("timezone" in jasminer.json, a
# POSIX TZ string), else the image's default; /etc/TZ serves every program.
_tz=$(sed -n 's/.*"timezone"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' /media/configs/jasminer.json 2>/dev/null | head -n 1)
[ -n "$_tz" ] || _tz="CST-8"
echo "$_tz" > /etc/TZ
export TZ="$_tz"

:<<BLOCK
#mac
if [ ! -f /media/configs/jasmac.txt ];then
	id2mac > /media/configs/jasmac.txt
fi
jasmac=`cat /media/configs/jasmac.txt`
ifconfig eth0 down
ifconfig eth0 hw ether $jasmac
ifconfig eth0 up
BLOCK

#gpio init
#reset
if [ ! -d /sys/class/gpio/gpio936 ];then
	echo 936 > /sys/class/gpio/export
fi

#ipreporter
if [ ! -d /sys/class/gpio/gpio937 ];then
	echo 937 > /sys/class/gpio/export
fi

#normal led
if [ ! -d /sys/class/gpio/gpio938 ];then
	echo 938 > /sys/class/gpio/export
	echo out > /sys/class/gpio/gpio938/direction
fi

#fault led
if [ ! -d /sys/class/gpio/gpio939 ];then
	echo 939 > /sys/class/gpio/export
	echo out > /sys/class/gpio/gpio939/direction
fi

#默认上电后红绿灯都亮，待jasminer进程起来后，绿灯灭，红灯亮，待连到矿池后，绿灯闪，红灯灭
echo 1 > /sys/class/gpio/gpio938/value
echo 1 > /sys/class/gpio/gpio939/value

#lighttpd passwd
if [ ! -f /media/configs/lighttpd-htdigest.user ] ; then
    cp /etc/lighttpd-htdigest.user /media/configs/lighttpd-htdigest.user
fi

#passwd
if [ ! -f /media/configs/shadow ];then
	cp /etc/shadow.factory	/media/configs/shadow
	chmod 0400 /media/configs/shadow
	rm -f /etc/shadow
	ln -s /media/configs/shadow /etc/shadow
fi

#pool & usr
if [ ! -f /media/configs/jasminer.json ]; then
	cp /etc/jasminer_x16.json.empty /media/configs/jasminer.json
:<<AGING
	cp /etc/jasminer.json.empty /media/configs/jasminer.json
	cnt=0
	while(( $cnt<100 ))
	do
		localIP=$( ifconfig eth0|awk -F "[ :]+" 'NR==2 {print $4}' )
		if [ ! -n "$localIP" ]; then
			let "cnt++"
		else
			break
		fi
		usleep 100000
	done
	IP3=`echo "$localIP"|awk -F '.' '{print $3}'`
	IP4=`echo "$localIP"|awk -F '.' '{print $4}'`
	IP_Suffix=.${IP3}x${IP4}
	if [ `grep -c "zksljasminer\." /media/configs/jasminer.json` -eq '0' ]; then
		sed -i "s/zksljasminer/zksljasminer$IP_Suffix/g" /media/configs/jasminer.json
	fi
AGING
fi

if [ ! -f /media/configs/wpa_supplicant.conf ]; then
	cp /etc/wpa_supplicant.conf /media/configs/wpa_supplicant.conf
else
	cp /media/configs/wpa_supplicant.conf /etc/wpa_supplicant.conf
fi
mkdir -p /var/run/wpa_supplicant