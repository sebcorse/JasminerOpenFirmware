#!/bin/sh
#set -x
#
# The settings of the Miner page: jasminer.json, the file the miner reads.

if [ ! -f /media/configs/jasminer.json ] ; then
	if [ -f /etc/jasminer_x16.json.empty ] ; then
		cp /etc/jasminer_x16.json.empty /media/configs/jasminer.json
	elif [ -f /media/configs/jasminer.json.factory ] ; then
		cp /media/configs/jasminer.json.factory /media/configs/jasminer.json
	fi
fi

cat /media/configs/jasminer.json
