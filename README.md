# JasminerOpenFirmware

English · [Русский](README.ru.md) · [中文](README.zh-CN.md)

**A ready-to-flash firmware for the Jasminer X16-Q, with an open-source miner and no fee.**

It is Sunlune's official firmware with its mining program replaced by
[jasre](https://github.com/sebcorse/jasminer), an open-source rewrite, and with
a reworked Miner page. Download the image, flash it from the miner's web page,
set your pools.

- **No fee:** every share goes to your pools.
- **SSH kept:** root access over SSH, as on the official firmware.
- **More memory for the ETHW DAG:** since epoch 840 the DAG no longer fits
  beside its cache in the chips' memory; jasre gives the cache's memory back to
  the DAG.
- **Two pools at once:** each of the three chips can mine its own pool, or its
  own coin (ETHW and ETC).
- **ETC switch, at your threshold:** a chip whose memory can no longer hold
  the whole ETHW DAG gets some hashes wrong; past the error rate you choose
  (70% by default), it moves to ETC, where the DAG fits.
- **Per-chip clock and voltage**, or one work mode for all.
- **Open:** the miner's sources and the image's recipe are public.

> **Use at your own risk.** The miner sets the chips' clock and voltage: a
> wrong setting can damage them. This project is not affiliated with Sunlune
> or Jasminer. It has been tested on the X16-Q only.

## Install

1. Download `JasminerOpenFirmware-X16-Q-<version>.tar.gz` from the
   [Releases](https://github.com/sebcorse/JasminerOpenFirmware/releases).
   Do not unpack it.
2. Open the miner's web page (type its IP address in a browser) and go to
   **Upgrade**.
3. Leave **Keep Settings** checked to keep your pools and settings. Choose the
   file and start the upgrade.
4. **Stay on the page until the miner restarts.** The page itself restarts the
   miner once the image is written: if you leave it too early, the miner keeps
   running its old firmware until its next restart. In that case, restart it
   from the **Reboot** page.
5. After the restart, the home page shows `Firmware: <version>`. Open the
   **Miner** page to check your pools and, under Advanced, the time zone
   (Europe/Paris by default).

![The Miner page, with example pools](docs/miner-page.png)

The official firmware flashes this image the same way: its Upgrade page
unpacks the archive and runs the `runme.sh` inside, which is Sunlune's own,
unchanged.

Each start takes a few minutes before the chips mine: memory test, then the
DAG (best measured for ETHW: 3 min 13 s with a cache server, see below).

### Pools

The Miner page has two pool groups, each with a main pool and a backup, and
each chip belongs to one group. To mine one coin only, fill the first group and
leave the three chips in it.

When a chip's memory can no longer hold the whole ETHW DAG, some of its hashes
are wrong. From the error rate set in **ETC Switch** (Advanced, 70% by
default), the chip moves to the group whose pool address contains `etc`, where
the DAG fits, until the next start. Put an ETC pool in the second group if you
want that: without one, such a chip is set aside. 0 moves a chip as soon as its
DAG does not fit.

### SSH

SSH stays open, as on the official firmware: `ssh root@<miner IP>`, password
`root`. The Admin page does not change it. Keep the miner on your local
network: never forward port 22 to it from the Internet.

### Cache server (optional)

At each start the miner computes the ethash cache, about 150 s. If a machine
on your network serves it (protocol in
[jasre's README](https://github.com/sebcorse/jasminer#the-ethash-cache-server-optional)),
enter its address in **Cache Server** (Advanced): the cache then arrives in
about 4 s. Leave it empty otherwise.

### Faster starts

| | Official firmware | JasminerOpenFirmware with a cache server |
|---|---|---|
| Start, until the three chips mine ETHW | 4 min 18 s to 4 min 51 s | 3 min 14 s to 3 min 46 s |
| Ethash cache | computed on the miner | downloaded in 3.4 to 5.8 s |

Measured on our machines: the official firmware in August 2026, before epoch
840, on two starts, counted from its connection to the pool, which comes a
little after its start; JasminerOpenFirmware in October 2026 at epoch 841, on
17 starts out of 20 (the others took 2 min 32 s, 4 min 12 s and 7 min 43 s).

Besides the cache server, the start is short because the three chips, and the
processor's two cores, work at the same time:

- **Memory test (DFT):** its 12 engines (3 chips × 4 meshes) run together, in
  about 30 s; one after the other, they take about 300 s.
- **Crossbar fill (CBSC):** about 10 s instead of the original 91 s, without
  the 1 ms pause after each block; each chip must be ready before the next one.
- **End of the ETHW DAG**, which the processor writes since epoch 840: each
  node is computed once and written to all the chips at once, one core
  computing ahead while the other writes.
- **ETC first:** on a machine that mines ETHW and ETC, the ETC chip mines
  without waiting for the ETHW chips (1 min 56 s after the start in our tests).
- **A chip's cache that comes out wrong** is rebuilt in 5 s, up to six times
  (three in the original), before the processor writes it (about 4 min).
- **Empty board slots** are probed once only: the X16-Q has one board.

## Back to the official firmware

Flash Sunlune's official archive the same way, from the **Upgrade** page:

| | |
|---|---|
| File | `JasMiner-X16-Q-20241014-141748.tar.gz` |
| SHA-256 | `cdb83ae09da92b40375589c15e4cac162bb19f38f6272ac026a8f34076b23806` |

## What changes compared with the official firmware

- `/usr/bin/jasminer.elf` is jasre: see
  [what it changes](https://github.com/sebcorse/jasminer#what-it-changes).
- The Miner page: two pool groups, per-chip clock and voltage or a work mode,
  ETC Switch, Bank Acceptance, Cache Server, Timezone.
- The default time zone is Europe/Paris instead of China time.
- No Wi-Fi: the Wi-Fi pages and the access point are removed, the miner uses
  its Ethernet port.
- Fewer services: NFS, rpcbind and inetd (telnet, ftp) are disabled. The
  Admin page changes the web password only, not the system's root password.
- The quick pool setup page is removed (the Miner page does it), and so is the
  log download.
- Sunlune's memory repair library (`librepairarm.so`) is removed: jasre has its
  own.

Everything else is Sunlune's official firmware 20241014-141748, unchanged.

## Build the image yourself

You need Linux (tested on Ubuntu 24.04) with sudo and `u-boot-tools`, the
official archive above, and what
[jasre's README](https://github.com/sebcorse/jasminer#what-you-need) lists.

```sh
# 1. jasre, at the version's tag
git clone --branch 20261026-1 https://github.com/sebcorse/jasminer.git
cd jasminer
tools/prepare_build.sh ~/Downloads/JasMiner-X16-Q-20241014-141748.tar.gz
make                       # -> build/jasre
cd ..

# 2. the image
git clone https://github.com/sebcorse/JasminerOpenFirmware.git
JasminerOpenFirmware/build_image.sh ~/Downloads/JasMiner-X16-Q-20241014-141748.tar.gz \
    jasminer/build/jasre 20261026-1
# -> JasminerOpenFirmware-X16-Q-20261026-1.tar.gz
```

The script refuses any other base archive, and any image too large for the
NAND area that receives it.

The image of release 20261026-1 is reproducible: same files, except the build
date in `/etc/machine`. Its jasre is byte for byte a build of the tag with
`arm-linux-gnueabihf-gcc` 13.3.0-6ubuntu2~24.04.1; with a later package, only
the compiler's version string and the build ID differ.

## Repository

| Path | Content |
|---|---|
| `build_image.sh` | Builds the image from the official archive and jasre. |
| `overlay/` | Our files, as they go into the image: pages, CGI, scripts. |
| `remove.txt` | The official files the image removes. |
| `docs/` | The pictures of this README. |

## Donations

JasminerOpenFirmware and jasre are free and take no fee. If you find them
useful, donations in ETHW are welcome:

`0x928D9302A37686Ece967816B81d35824200A3976`

## License

GPL-3.0-or-later, see [LICENSE](LICENSE). Copyright (C) 2026 sebcorse.

Some files of `overlay/` are modified versions of files of Sunlune's official
firmware. The release image holds Sunlune's official system, unchanged except
for what is listed above; the jasre inside it is GPL-3.0-or-later, with its
sources at [sebcorse/jasminer](https://github.com/sebcorse/jasminer).
Jasminer and Sunlune are trademarks of their owners.
