#!/bin/sh


eth0_status=

fun_eth0_open(){
    ifconfig | grep "eth0" >> /dev/null
    if [ $? -ne 0 ];then 
    	ifconfig eth0 up > /dev/null 2>&1
	fi
}

fun_wlan_flush_kill(){
    :   # wifi removed
}

fun_eth0_flush(){
    # echo "eth0 f"
    ip addr flush dev eth0
}


fun_wlan_con_info(){
    :   # wifi removed
}


fun_eth0_status(){
    # eth0 status 1 or 0
    eth0_status=$(cat /sys/class/net/eth0/carrier)
    if [ $? -eq 0 ]; then
        if [ "${eth0_status}" -eq 0 ]; then
        # echo "eth0 a"
            route | grep wlan0
            if [ $? -eq 0 ]; then
                # echo "eth0 a 1"
                route | grep wlan0 | grep default
                if [ $? -ne 0 ]; then
                # echo "eth0 a 2"
                    fun_eth0_flush
                    fun_wlan_flush_kill
                    fun_wlan_con_info
                fi
            fi
        else
        # echo "eth0 b"
            ifconfig eth0 | grep "inet addr" > /dev/null
            if [ $? -ne 0 ]; then
                # echo "eth0 b 1"
                fun_wlan_flush_kill
                sync
                /etc/init.d/network.sh restart >/dev/null
                fun_wlan_con_info
            fi
        fi
    else
        fun_eth0_open
    fi
}





# ---------------------------------------------------------------------------
# WIFI REMOVED: only eth0 is watched.
#
# The stock script raised a wifi ACCESS POINT as soon as eth0 lost its link and
# meant to stop it when the cable came back, but looked for its processes with
# "ps -ef | grep hostapd": BusyBox accepts -ef and ignores it (short names
# only), so the access point survived forever, wlan0 going up and down every
# twelve seconds. The wifi connection functions served a web page that is gone.
#
# fun_eth0_status is KEPT as is: it restarts the network when eth0 has a link
# but no address, a real safety net.
# ---------------------------------------------------------------------------
while true; do
    fun_eth0_status
    sleep 5s
done




