#!/bin/sh

echo {

# miner info
_minertype=`sed -n 2p /etc/machine`
_fs_version=`sed -n 1p /etc/machine`

# system info
_uptime=`uptime | awk -F "," '{print $1}'`
_uptime=${_uptime/*up/}
_loadaverage=`uptime | awk -F "average:" '{print $2}'`
_mem_total=`free | grep Mem | awk '{print $2}'`
_mem_used=`free | grep Mem | awk '{print $3}' `
_mem_free=`free | grep Mem | awk '{print $4}' `


echo \"minertype\":\"${_minertype}\",
echo \"fs_version\":\"${_fs_version}\",

echo \"uptime\":\"${_uptime}\",
echo \"loadaverage\":\"${_loadaverage}\",
echo \"mem_total\":\"${_mem_total}\",
echo \"mem_used\":\"${_mem_used}\",
echo \"mem_free\":\"${_mem_free}\",

ifconfig eth0 | grep "inet addr" > /dev/null
if [ $? -eq 0 ];then 
	_conn_type=ETH0
	#network info
	cat /media/configs/network.conf | grep "dhcp=true" >> /dev/null
	if [ $? -eq 0 ];then
		_nettype=DHCP
	else
		_nettype=Static
	fi
	_macaddr=`ifconfig eth0 | grep HWaddr | awk '{print $5}'`
	_ipaddress=`ifconfig eth0 | grep "inet addr:" | awk '{print $2}' | cut -b 6-`
	_netmask=`ifconfig eth0 | grep "inet addr:" | awk '{print $4}' | cut -b 6-`
	_gateway=`netstat -rn | grep "UG" | awk '{print $2}'`
	# _dnsservers=`cat /etc/resolv.conf | awk '{print $2}'`
	_dns1=$(cat /etc/resolv.conf | grep 'nameserver' | awk -F ' ' '{print $2}' | sed -n '1p')
	_dns2=$(cat /etc/resolv.conf | grep 'nameserver' | awk -F ' ' '{print $2}' | sed -n '2p')



else
	# The wifi was removed: eth0 without an address, not a switch to wlan0
	# (an interface nothing brings up any more, announced as "WLAN" on a wired
	# machine).
	_conn_type=ETH0
	_nettype=DHCP
	_macaddr=`ifconfig eth0 | grep HWaddr | awk '{print $5}'`
	_ipaddress=
	_netmask=
	_gateway=
	_dns1=
	_dns2=

fi
echo \"conn_type\":\"${_conn_type}\",
echo \"nettype\":\"${_nettype}\",
echo \"macaddr\":\"${_macaddr}\",
echo \"ipaddress\":\"${_ipaddress}\",
echo \"netmask\":\"${_netmask}\",
echo \"gateway\":\"${_gateway}\",
echo \"dns1\":\"${_dns1}\",
echo \"dns2\":\"${_dns2}\"

echo }