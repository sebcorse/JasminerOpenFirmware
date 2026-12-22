#!/bin/bash
# Build a JasminerOpenFirmware image for the Jasminer X16-Q.
#
#   build_image.sh JasMiner-X16-Q-20241014-141748.tar.gz <jasre> <version>
#
#   <jasre>    the miner, built from https://github.com/sebcorse/jasminer
#              (make standalone, then build/jasre)
#   <version>  shown on the Status page, e.g. 20261026-1
#
# Writes JasminerOpenFirmware-X16-Q-<version>.tar.gz in the current directory
# (or in $OUT). Linux only: needs sudo (to mount the file system), mkimage
# (u-boot-tools), md5sum, and optionally pigz.
#
# THE BASE IS SUNLUNE'S OFFICIAL ARCHIVE, the latest one (20241014-141748), and
# no other: everything we change is applied here, on top of it. Its two files
# are checked by their md5 and any other base is refused, an image of ours
# included: it would carry over whatever that image held, and what we removed
# since would come back.
#
# THE SIZE LIMIT IS ENFORCED HERE. An image larger than the NAND ramdisk area
# overflows mtd1 and overwrites the next partition: the machine then stays stuck
# in the bootloader. nandwrite -p -s 0x0 /dev/mtd1 has nothing that stops it at
# the partition boundary; the only safeguard is upstream, and this script
# REFUSES to deliver beyond it.

set -euo pipefail

usage="usage: build_image.sh JasMiner-X16-Q-20241014-141748.tar.gz <jasre> <version>"
BASE=${1:?$usage}
JASRE=${2:?$usage}
VERSION=${3:?$usage}

abs() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
BASE=$(abs "$BASE")
JASRE=$(abs "$JASRE")
OUT=$(cd "${OUT:-$PWD}" && pwd)

HERE=$(cd "$(dirname "$0")" && pwd)
OVERLAY=$HERE/overlay        # our files, as they go into the image
REMOVE=$HERE/remove.txt      # the official files we remove
TZFILE=/usr/share/zoneinfo/Europe/Paris
for f in "$BASE" "$JASRE" "$OVERLAY" "$REMOVE" "$TZFILE"; do
  [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
TMP=$(mktemp -d)
trap 'sudo umount "$TMP/mnt" "$TMP/v/m" 2>/dev/null || true; rm -rf "$TMP"' EXIT

echo "== 1. unpacking $(basename "$BASE")"
mkdir -p "$TMP/base" && tar xzf "$BASE" -C "$TMP/base"
OFFICIAL_URAMDISK_MD5=0f6581e0a80f17ff2df9e41758e07322
OFFICIAL_RUNME_MD5=cde442df4c1501d3014fa0eb3d4ffb0c
md5_of() { md5sum "$1" 2>/dev/null | cut -c1-32; }
if [ "$(md5_of "$TMP/base/uramdisk.image.gz")" != "$OFFICIAL_URAMDISK_MD5" ] ||
   [ "$(md5_of "$TMP/base/runme.sh")" != "$OFFICIAL_RUNME_MD5" ]; then
  echo "REFUSING: $(basename "$BASE") is not Sunlune's archive 20241014-141748."
  exit 1
fi
REF=$(wc -c < "$TMP/base/uramdisk.image.gz")
echo "   stock uramdisk: $REF bytes"

cd "$TMP"
dd if=base/uramdisk.image.gz of=rd.gz bs=64 skip=1 status=none
gunzip -c rd.gz > rd.ext2

echo "== 2. installing our files"
mkdir -p mnt && sudo mount -o loop rd.ext2 mnt
# overlay/ holds OUR files only, as they go into the image: they add to or
# replace the official ones. Files only, so that no directory of the image
# changes; owned by root and mode 755 like the official files, whoever runs the
# build and whatever their umask.
( cd "$OVERLAY" && find . -type f -print0 |
    tar --owner=0 --group=0 --numeric-owner --mode=0755 --null --no-recursion \
        -T - -cf - ) | sudo tar xf - -C mnt
echo "   $(cd "$OVERLAY" && find . -type f | wc -l) files from overlay/"

# And the official files we remove, from remove.txt. The base is fixed: a
# listed file that is missing is a mistake in the list, and stops the build.
{ grep -v '^[[:space:]]*\(#\|$\)' "$REMOVE" || true; } | while read -r f; do
  if [ ! -e "mnt/$f" ]; then
    echo "remove.txt: $f is not in the official image"
    exit 1
  fi
  sudo rm -f "mnt/$f"
  echo "   removed: $f"
done

# DECOY (JASRE_FW_DECOY=1): a TEST image, for development. A sleeping script
# takes the miner's place, so that the factory monitor (which restarts it every
# 20 s when "ps | grep jasminer.elf" finds nothing) is satisfied WITHOUT
# anything touching the serial bus or the ASICs: two masters on that bus freeze
# it. The real miner stays available as jasminer.elf.real for a manual start.
if [ "${JASRE_FW_DECOY:-0}" = "1" ]; then
  sudo cp "$JASRE" mnt/usr/bin/jasminer.elf.real
  sudo tee mnt/usr/bin/jasminer.elf >/dev/null <<'DECOY'
#!/bin/sh
# TEST IMAGE: decoy. Holds the miner's place to keep monitor quiet; touches
# NEITHER the serial bus NOR the ASICs. The real miner is
# /usr/bin/jasminer.elf.real, to start by hand if needed.
while true; do sleep 3600; done
DECOY
  sudo chmod 755 mnt/usr/bin/jasminer.elf.real
  echo "   *** TEST IMAGE: decoy installed, real miner as jasminer.elf.real ***"
else
  sudo cp "$JASRE" mnt/usr/bin/jasminer.elf
fi
sudo cp "$TZFILE"  mnt/etc/localtime          # otherwise a process without TZ writes in UTC

# ---------------------------------------------------------------------------
# DEFAULT TIME ZONE = Europe/Paris instead of the stock CST-8 (China time),
# for a machine whose Miner page has no timezone chosen ("timezone" absent
# from jasminer.json). jas_env_init.sh writes /etc/TZ at boot and is the
# reference; jasminer.sh and /etc/profile follow; /etc/localtime is copied
# just above.
# ---------------------------------------------------------------------------
PARIS_TZ='CET-1CEST,M3.5.0,M10.5.0/3'
sudo sed -i "s|_tz=\"CST-8\"|_tz=\"$PARIS_TZ\"|" mnt/etc/jas_env_init.sh 2>/dev/null || true
sudo sed -i "s|_tz=\"CST-8\"|_tz=\"$PARIS_TZ\"|" mnt/etc/init.d/jasminer.sh 2>/dev/null || true
sudo sed -i "s|_tz=\"CST-8\"|_tz=\"$PARIS_TZ\"|" mnt/www/pages/cgi-bin/set_pools.cgi 2>/dev/null || true
sudo sed -i "s|TZ='CST-8'|TZ='$PARIS_TZ'|g" mnt/etc/profile 2>/dev/null || true
# /usr/bin/monitor (factory script) forces TZ='CST-8' for its ntpdate/date,
# which leaks China time into the processes it restarts (the miner included).
# Set to the default zone; its ntpdate server is NOT touched.
sudo sed -i "s|TZ='CST-8'|TZ='$PARIS_TZ'|g" mnt/usr/bin/monitor 2>/dev/null || true
echo "   default time zone: $PARIS_TZ"
# THE ACCESS POINT SCRIPTS: NEUTRALIZED, NOT DELETED. /usr/bin/ip_reporter, a
# factory binary, still calls ./etc/wifi_ap.sh: deleting the file would make
# that call fail unpredictably, a script that exits at once is safer.
for w in wifi_ap.sh ap_light.sh; do
  [ -e "mnt/etc/$w" ] || continue
  printf '#!/bin/sh\n# Wifi access point removed. See etc/init.d/eth_route.sh.\nexit 0\n' \
    | sudo tee "mnt/etc/$w" >/dev/null
  sudo chmod 755 "mnt/etc/$w"
  echo "   neutralized: etc/$w"
done

sudo chmod 755 mnt/usr/bin/jasminer.elf mnt/etc/init.d/jasminer.sh mnt/www/pages/cgi-bin/*.cgi
sudo sed -i "s|<strong>20[0-9-]*</strong>|<strong>$VERSION</strong>|" mnt/www/pages/index.html

# /etc/machine: line 1 = build date, served as is by index.cgi under the
# "fs_version" key; line 2 = model, kept.
BUILD_DATE=$(LC_ALL=C date "+%a %b %e %H:%M:%S %Z %Y")
MODEL=$(sudo sed -n 2p mnt/etc/machine)
printf '%s\n%s\n' "$BUILD_DATE" "$MODEL" | sudo tee mnt/etc/machine >/dev/null
echo "   /etc/machine : $BUILD_DATE / $MODEL"

echo "== 3. zeroing the free space"
# Deleting a file does not zero its blocks: the leftovers do not compress and
# the image GROWS instead of shrinking.
sudo dd if=/dev/zero of=mnt/ZERO bs=1M status=none 2>/dev/null || true
sync; sudo rm -f mnt/ZERO; sync
sudo umount mnt

echo "== 4. recompression and u-boot header"
# pigz spreads the compression over several cores; the output is standard gzip.
if command -v pigz >/dev/null 2>&1; then
  pigz -9 -c rd.ext2 > rd_new.gz
else
  gzip -9 -c rd.ext2 > rd_new.gz
fi
mkimage -A arm -O linux -T ramdisk -C gzip -a 0 -e 0 -n "" -d rd_new.gz uramdisk.image.gz >/dev/null

SIZE=$(wc -c < uramdisk.image.gz)
echo "   uramdisk produced: $SIZE bytes ($(( (SIZE - REF) / 1024 )) KiB difference)"

# ---------------------------------------------------------------------------
# THE SAFEGUARD. Not negotiable.
# ---------------------------------------------------------------------------
# The NAND ramdisk area, from the U-Boot console log:
#   nand erase 0x2800000 0x2600000     ->  0x2800000 to 0x4E00000
# i.e. 0x2600000 = 39,845,888 bytes. Beyond it, nandwrite writes into the next
# area without a word. The factory image is 39,653,579 B: 192 KB of margin.
LIMIT=39845888
if [ "$SIZE" -ge "$LIMIT" ]; then
  echo
  echo "REFUSING TO DELIVER: $SIZE bytes for an area of $LIMIT."
  echo "Overflow of $(( (SIZE - LIMIT) / 1024 )) KiB: nandwrite would write"
  echo "into the next partition and the machine would no longer boot."
  exit 1
fi
if [ "$SIZE" -ge "$REF" ]; then
  echo "WARNING: larger than the stock image ($REF B), reduced margin."
fi

echo "== 5. archive"
# runme.sh is Sunlune's, unchanged: the Upgrade page runs it to write the
# image to the NAND, as it does with the official archive.
cp base/runme.sh .
md5sum uramdisk.image.gz  > md5.txt
md5sum runme.sh          >> md5.txt
TARGET=$OUT/JasminerOpenFirmware-X16-Q-$VERSION.tar.gz
tar czf "$TARGET" uramdisk.image.gz runme.sh md5.txt

echo "== 6. reading back the delivered image"
# Check what will REALLY be flashed, not what we think we put in it.
mkdir -p v && tar xzf "$TARGET" -C v
dd if=v/uramdisk.image.gz of=v/x.gz bs=64 skip=1 status=none
gunzip -c v/x.gz > v/x.ext2
mkdir -p v/m && sudo mount -o loop,ro v/x.ext2 v/m
printf "   version   : %s\n" "$(sudo grep -o '<strong>20[0-9][^<]*' v/m/www/pages/index.html)"
printf "   elf       : %s\n" "$(sudo md5sum v/m/usr/bin/jasminer.elf | cut -c1-32)"
printf "   localtime : %s B\n" "$(sudo stat -c%s v/m/etc/localtime)"
sudo umount v/m

echo
echo "DELIVERED: $TARGET  ($(wc -c < "$TARGET") bytes)"
