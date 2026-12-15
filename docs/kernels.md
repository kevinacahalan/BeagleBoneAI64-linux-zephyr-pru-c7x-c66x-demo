# Two 7.3 kernels

The Debian image and the Yocto image both run Linux 7.3.5, from two trees:

- **BeagleBoard 7.3** (`7.3.5-arm64-k3-r13`, `PREEMPT_RT`), on the Debian 13.8 image, is BeagleBoard.org's `arm64-k3` build.
- **TI 7.3** (`7.3.5-ti`), on the Yocto image, is TI's staging kernel, branch `ti-linux-7.3.y` of `ti-linux-kernel`, at the commit `meta-ti` pins, booted with TI's U-Boot 2027.01. `meta-ti` selects both with `TI_PREFERRED_BSP = "ti-7_3"`. `meta-beagle`'s own default for this board is BeagleBoard's TI-based 6.12.

At Linux 7.3.5, `ti-linux-7.3.y` is close to upstream and does not yet carry the out-of-tree `pru_rproc` virtio kick or `RP_MBOX_SHUTDOWN` remoteproc handshake that TI kept in `ti-linux-6.18.y`. As a result, both 7.3 kernels need the same two driver fixes (`pru_rproc` and `ti_k3_r5_remoteproc`) and both rely on `ai64 shutdown` before stopping R5Fs and DSPs:

| | BeagleBoard 7.3 (Debian 13.8) | TI 7.3 (Yocto Poky) |
| --- | --- | --- |
| RPMsg to an ICSSG core | No `.kick` and no vring interrupt in `pru_rproc`, so RTU0's RPMsg firmware does not start. The patched out-of-tree module adds them back. | Same in upstream/TI 7.3. Patch `0002` in `meta-ai64` adds them to `pru_rproc`. |
| Shutdown request before a stop (`RP_MBOX_SHUTDOWN`) | Sends none. `ai64 shutdown` sends it to each R5F and DSP before `ai64-demo` stops it. | Sends none in 7.3.5. `ai64-demo` checks `/proc/kallsyms` for `notify_shutdown_rproc`, so it sends `ai64 shutdown` here and automatically yields if a later TI 7.3 update forward-ports the handshake. |
| Stopping an R5F | Powers the core off, which the device manager refuses. The core is stuck until a power cycle. The patched module keeps it powered. | The same power-off. Patch `0001` in `meta-ai64` keeps it powered. |
| Stopping a C66x | Asserts the local reset. Works as shipped. | Asserts the local reset. Works as shipped. |
| Stopping the C7x | Works after `ai64 shutdown`. | Works after `ai64 shutdown`. |
| How the fixes get in | Two out-of-tree modules, built against the board's headers and installed in `/lib/modules/<kernel>/updates/`. The kernel marks them with taint flag `O`. Rebuild after every kernel upgrade. | Two patches applied to the kernel source in the Yocto build. |
| Device tree | BeagleBoard-DeviceTrees `v7.3.x`. It adds a pinmux file for BeagleBoard's overlays. | The kernel's own. The remote-core, ICSSG, and carveout nodes are the same as BeagleBoard's. |

Neither device tree gives any ICSSG core a vring interrupt, so on both images the overlay gives ICSSG0 RTU0 one, and neither reserves the fabric's DDR, so the overlay does that too. The firmware images, the overlay, and `ai64` are the same for both. `ai64-demo` checks `/proc/kallsyms` for `notify_shutdown_rproc` and runs `ai64 shutdown` whenever the running kernel does not send `RP_MBOX_SHUTDOWN` itself.

## Why Debian needs two patched modules

The BeagleBoard 7.3 kernel needs two fixes for this demo. `build.sh kmod` builds both against the board's own headers, with the demo's own module, `ai64_la` (below), and `install-beagle.sh` puts them in `/lib/modules/<kernel>/updates/`, which the kernel prefers.

**`pru_rproc`.** RPMsg is two ring buffers in shared memory, plus a doorbell in each direction. On a PRU core the Linux-to-PRU doorbell is the remoteproc `.kick` operation, which raises an ICSSG system event; the PRU-to-Linux doorbell is a "vring" interrupt. Upstream and BeagleBoard 7.3 `pru_rproc` have neither, and Linux refuses to start RPMsg firmware with `.kick method not defined`. `beagle-linux/kernel/pru_rproc/` is the 7.3 driver with TI's kick and vring handler added back, the same patch as the PocketBeagle 2 demo, and one more change: a core whose firmware has no RPMsg (every ICSSG core here but ICSSG0 RTU0) starts without a vring interrupt. Neither image's J721E device tree has a vring interrupt for any ICSSG core, so the overlay gives RTU0 one, from ICSSG0's interrupt controller (system event 20, host interrupt 4).

**`ti_k3_r5_remoteproc`.** The stock driver can start an R5F core once. Stopping it then powers the core module off through the device manager, which refuses (`module-reset assert failed, ret = -19`) and leaves the core stuck in transition. Every later start fails with `module-reset deassert failed, ret = -19` until a power cycle. `beagle-linux/kernel/k3_r5_rproc/` is the 7.3 driver with that power-off taken out: stopping a core asserts its reset and leaves it powered. With it, `ai64-demo` can restart all four R5F cores as often as you like.

**`ai64_la`** is not a fix but the demo's own module, on both images: `/dev/ai64-la` maps the logic analyzer's ring cached for `ai64 la` to read: raw reads run about six times as fast as through `/dev/mem` (1.27 GB/s against 220 MB/s), and the live limit doubles, from 150 to 300 MB/s ([ICSSG1: a logic analyzer](../pru/logic_analyzer/README.md#how-it-works)). On the Yocto image the `ai64-la-mod` recipe builds it. `ai64-demo` loads it; without it, `ai64 la` reads through `/dev/mem`.

If you don't need RPMsg on an ICSSG core, shared memory, as RTU1 and the ICSSG1 cores use, works with the stock `pru_rproc`. If you start an R5F only once per boot, the stock R5F driver is fine.
