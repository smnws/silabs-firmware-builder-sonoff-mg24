# Silicon Labs Firmware Builder — SONOFF Dongle Plus MG24 (OpenThread RCP)

> [!NOTE]
> **Unofficial community fork** of [NabuCasa/silabs-firmware-builder](https://github.com/NabuCasa/silabs-firmware-builder) — not affiliated with, maintained, or endorsed by Nabu Casa, Silicon Labs, or ITEAD/SONOFF. Compiled firmwares are intended solely for EFR32MG24 hardware and are provided as-is without warranty; flash at your own risk.

This interim test branch builds pre-release OpenThread RCP images for the **SONOFF Dongle Plus MG24** (`EFR32MG24A420F1536IM48`) on **Simplicity SDK 2026.12.0** (`OpenThread 3.2.0.1`) with **Arm Toolchain for Embedded (ATfE) LLVM 23.1.0**, full LTO, and both no-flow-control and bounded-wait software flow-control variants.

## Prebuilt Releases

If you only want to flash the firmware without building it yourself, download the latest `.gbl` files from the [GitHub Releases](https://github.com/smnws/silabs-firmware-builder-sonoff-mg24/releases) page and jump straight to [Flashing](#flashing).

## SONOFF Dongle Plus MG24 Variants

All variants share the same hardware and hardening configuration (`38.4 MHz` HFXO `CTUNE=130`, `EUSART1` on `PC1`/`PC2`, `OPENTHREAD_CONFIG_MLE_MAX_CHILDREN=64`, `32` radio RX buffers, `256 B` HDLC TX chunks, `WDOG0` hardware watchdog at priority `1` with crash dump, LLVM 23.1.0 `-O2` + `-flto=full`, `disable_gp_rx_filter.patch`, `eusart_baudrate_round.patch`, `csl_csma_cca_threshold.patch`, and `uart_rx_drop_memset.patch`):

| Variant | Manifest | Baudrate | Flow Control | NCP TX / VCOM RX / Radio RX | Notes |
| :--- | :--- | :---: | :---: | :---: | :--- |
| **`460800` No Flow (Recommended for stock/unpatched OTBR)** | [`dongle_plus_mg24_openthread_rcp_460800_no_flow.yaml`](manifests/sonoff/dongle_plus_mg24/dongle_plus_mg24_openthread_rcp_460800_no_flow.yaml) | `460800` | None | `4096 B` / `512 B` / `32` | **Recommended default for unpatched OTBR / Home Assistant OTBR add-on** (`cfmakeraw()` disables host `IXON`/`IXOFF`). Matches ZBT-2 baudrate and UART buffers |
| **`460800` SW Flow** | [`dongle_plus_mg24_openthread_rcp_460800_sw_flow.yaml`](manifests/sonoff/dongle_plus_mg24/dongle_plus_mg24_openthread_rcp_460800_sw_flow.yaml) | `460800` | `XON`/`XOFF` | `4096 B` / `512 B` / `32` | Only if host enables `IXON`/`IXOFF`. Includes bounded-wait TX watchdog protection |
| **`1000000` No Flow** | [`dongle_plus_mg24_openthread_rcp_1000000_no_flow.yaml`](manifests/sonoff/dongle_plus_mg24/dongle_plus_mg24_openthread_rcp_1000000_no_flow.yaml) | `1000000` | None | `8192 B` / `1024 B` / `32` | High-speed UART for unpatched OTBR (set OTBR baudrate to `1000000`) with doubled UART buffers and `6 dBm` actual boot TX power |
| **`1000000` SW Flow** | [`dongle_plus_mg24_openthread_rcp_1000000_sw_flow.yaml`](manifests/sonoff/dongle_plus_mg24/dongle_plus_mg24_openthread_rcp_1000000_sw_flow.yaml) | `1000000` | `XON`/`XOFF` | `8192 B` / `1024 B` / `32` | High-speed UART with doubled UART buffers, `6 dBm` actual boot TX power, and bounded-wait SW flow control |

### Key firmware fixes
* **Software flow-control scanner and FIFO ordering fix** (*`sw_flow` variants only*, `src/openthread_rcp/sdk_patches/2026.12/uart_sw_flow_scan_boundary.patch`). Keeps `ctrl_char_scan_ptr` at the first unscanned byte (or `NULL` when the RX ring is full and completely scanned or superseded), pauses LDMA once per TX byte inside `scan_for_ctrl_char()`, and clears `ctrl_char_scan_ptr` to `NULL` in `__uart_async_rx_dma_callback()` when a newer `XON`/`XOFF` arrives in the hardware FIFO while the ring is full. Older unscanned ring bytes can no longer overwrite newer FIFO control bytes, ordinary ring bytes stay in order during `read_rx_buffer()`, and `update_ring_buffer()` restores `ctrl_char_scan_ptr` once room is freed.
* **Software flow-control watchdog fix** (*`sw_flow` variants only*, `src/openthread_rcp/sdk_patches/2026.12/uart_tx_bounded_wait_sw_flow.patch` + `uart_tx_drop_on_timeout.patch`). Stock SiSDK `nolock_uart_write()` spins indefinitely while `uart_context->xon == false`, starving the bare-metal OpenThread superloop and causing a `WDOG0` reset whenever the host holds `XOFF`. This patch caps continuous `XOFF` stalls at **50 ms** and elapsed time from the first `XOFF` stall within a write call at **150 ms** via `sl_sleeptimer_get_tick_count()` (computed lazily on XOFF for zero normal-path overhead), propagates `SL_STATUS_TIMEOUT` through `uart_write()`, and lets `uart_tx_drop_on_timeout.patch` report completion so `WDOG0` stays serviced. On timeout, OpenThread discards the stalled HDLC chunk (up to `256 B`), which can truncate an in-flight frame or drop multiple frames queued in that chunk, letting OTBR recover on subsequent frames. (`no_flow` variants drop both patches because `sw_flow_control` is disabled, `xon` remains `true`, and `eusartHwFlowControlNone` never stalls TX.) Simplicity SDK 2026.12.0 marks `SL_IOSTREAM_EUSART_UART_FLOW_CTRL_SOFT` deprecated, though it still aliases `SLI_IOSTREAM_EUSART_UART_FLOW_CTRL_SOFT`.
* **EUSART baudrate rounding** (*all variants*, `src/openthread_rcp/sdk_patches/2026.12/eusart_baudrate_round.patch`). Replaces integer truncation in `EUSART_BaudrateSet()` with 32-bit nearest-integer rounding. On `38.4 MHz` HFXO with `eusartOVS16`, `460800` baud uses `clkdiv=1080` (`459880 Hz`, `-0.20%` error) and `1000000` baud uses `clkdiv=360` (`997403 Hz`, `-0.26%` error).
* **CSL scheduled TX CCA threshold fix** (*all variants*, `src/openthread_rcp/sdk_patches/2026.12/csl_csma_cca_threshold.patch`). Copies `sli_ot_radio_interface_get_cca_threshold()` into `cslCsmaConfig.cca_threshold_dbm` before `sli_ot_radio_interface_rail_start_scheduled_cca_csma_tx()`, matching normal CSMA TX behavior.
* **UART RX buffer clear removal** (*all variants*, `src/openthread_rcp/sdk_patches/2026.12/uart_rx_drop_memset.patch`). Removes the redundant `memset(sReceiveBuffer, 0, IOSTREAM_RX_BUFFER_SIZE)` call on every `processReceive()` call because `sReceiveBuffer` is static `.bss`, `sl_iostream_read()` writes `bytes_read`, and `otPlatUartReceived()` reads only `bytes_read` bytes.
* **HDLC TX chunk size** (*all variants*, `OPENTHREAD_CONFIG_NCP_HDLC_TX_CHUNK_SIZE=256`). Reduces the HDLC TX buffer in `sNcpRaw` from `2048 B` to `256 B`, saving `1,792 B` of static RAM and capping each blocking UART write call at `256 B`.
* **Green Power RX filter fix** (*all variants*, `src/openthread_rcp/sdk_patches/2026.12/disable_gp_rx_filter.patch`). Prevents misclassification of zero-payload IEEE 802.15.4-2003 MAC commands.
* **Hardware watchdog** (*all variants*, `nabucasa/watchdog`). Enables `WDOG0` (~4 s reset, ~3 s warning interrupt) at NVIC priority `1` so `WDOG0_IRQHandler` preempts `CORE_ATOMIC_BASE_PRIORITY_LEVEL` (`3`) and priority-`5` peripheral interrupts to capture `halCrashInfo` during hangs.

---

## Building Firmwares

### 1. Download ATfE LLVM 23.1.0 Toolchain
Supported on `x86_64` and `arm64`/`aarch64` Linux hosts (SHA-256 verified):

```bash
./tools/setup_toolchain.sh
```

### 2. Download Simplicity SDK 2026.12.0
Fetch the pinned Simplicity SDK 2026.12.0 package into `sdks/` (SHA-256 verified):

```bash
./tools/setup_sdk.sh
```

### 3. Build with Docker
Run the build inside Nabu Casa's prebuilt container. The container provides `slc-cli` 6.0.22 and Simplicity SDK `2026.6.1` and `2026.6.2`, and `tools/build_project.py` picks up Simplicity SDK `2026.12.0` from `sdks/`:

```bash
# Recommended default for unpatched OTBR (460800 baud, no flow control)
mkdir -p outputs
docker run --rm \
  --user "$(id -u):$(id -g)" \
  -e HOME=/tmp \
  -e PYTHONDONTWRITEBYTECODE=1 \
  -v "$(pwd):/repo" \
  -w /repo \
  ghcr.io/nabucasa/silabs-firmware-builder:cf5d48af0aac8b31 \
  --manifest manifests/sonoff/dongle_plus_mg24/dongle_plus_mg24_openthread_rcp_460800_no_flow.yaml \
  --build-dir build/sonoff_mg24 \
  --output-dir outputs \
  --output gbl --output hex --output out
```

Swap `--manifest` for any of the four files in `manifests/sonoff/dongle_plus_mg24/`.

Built `.gbl`, `.hex`, and `.out` files are written to `outputs/`.

---

## Flashing

Flash the generated `.gbl` with [`universal-silabs-flasher`](https://github.com/NabuCasa/universal-silabs-flasher):

```bash
universal-silabs-flasher \
  --device /dev/serial/by-id/usb-SONOFF_SONOFF_Dongle_Plus_MG24_...-if00-port0 \
  --bootloader-reset rts_dtr \
  flash \
  --firmware outputs/dongle_plus_mg24_openthread_rcp_460800_no_flow_3.2.0.1_GitHub-e577777c3_gsdk_2026.12.0.gbl \
  --probe-methods bootloader:115200,ezsp:115200,spinel:460800,spinel:1000000
```

> [!NOTE]
> **Host-side OTBR Flow Control**: OpenThread's POSIX `HdlcInterface::OpenFile()` calls `cfmakeraw()`, which clears Linux `IXON`/`IXOFF` every time the serial port is opened. If you run stock OTBR without modifying the host TTY, prefer the `no_flow` variants so the RCP never emits raw `XON`/`XOFF` control bytes into the HDLC stream. If you use a `sw_flow` variant and want bidirectional `XON`/`XOFF` from the host, re-enable it on the TTY (`stty -F /dev/ttyUSB0 ixon ixoff -ixany -crtscts`, or whatever device path OTBR maps the CP2102N bridge to) after OTBR opens the port, or patch OTBR's `hdlc_interface.cpp` to support software flow control natively.

---

## Upstream Nabu Casa Reference

The project templates and manifests in this repository are generic and also support Home Assistant Connect ZBT-1/SkyConnect, ZBT-2, ZWA-2, and Yellow.

### Size Limits
Two optional `gbl` keys fail the build when an image does not fit:

- **`max_app_end`:** the application, including its ECDSA or CRC32 signature, must end at or below this address.
- **`max_size`:** the largest allowed GBL file size in bytes.

### Setting up Simplicity Studio (for development)
If you are developing using Simplicity Studio, note that each project can use a different SDK release. To manually manage SDKs:

1. Clone a specific version of the Gecko / Simplicity SDK into `~/SimplicityStudio/SDKs/`.
2. Open preferences, navigate to **Simplicity Studio > SDKs**, click **Add SDK...**, and browse to the folder.
3. Once added, select its entry and click **Add Extension...** to register extensions from this repo.
