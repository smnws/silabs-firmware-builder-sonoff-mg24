# SL-OPENTHREAD/3.2.0.1_GitHub-e577777c3
Hardening pre-release built with OpenThread 3.2.0 (revision 1, Thread 1.4) from Simplicity SDK 2026.12.0 and ATfE LLVM 23.1.0 LTO.

- Bumped `version_overrides.openthread_revision` from `0` to `1` (`SL-OPENTHREAD/3.2.0.1_GitHub-e577777c3`) so hardened builds are distinct from the initial `beta.1` `3.2.0.0` images.
- Fixed the `sw_flow` `scan_for_ctrl_char()` boundary bug and full-ring FIFO control-byte ordering bug in `sl_iostream_uart.c` (`uart_sw_flow_scan_boundary.patch`) so isolated `XON`/`XOFF` bytes and the oldest byte in a full or wrapped RX ring are scanned with a single LDMA pause per TX byte, newer `XON`/`XOFF` bytes read from the hardware FIFO in `__uart_async_rx_dma_callback()` clear `ctrl_char_scan_ptr` to `NULL` so older unscanned ring bytes cannot overwrite them, and `read_rx_buffer()`/`update_ring_buffer()` keep ordinary ring bytes in order and restore `ctrl_char_scan_ptr` once room is freed.
- Clarified `uart_tx_drop_on_timeout.patch` behavior: timing out on `XOFF` reports completion so the superloop keeps servicing `WDOG0`, discarding the stalled HDLC chunk (up to `256 B`), which can truncate an in-flight frame or drop multiple frames queued in that chunk before OTBR recovers on subsequent frames.
- Raised radio RX buffer count from `16` to `32` on both `460800` variants so all four variants have `32` radio RX buffers.
- Set `OPENTHREAD_CONFIG_NCP_HDLC_TX_CHUNK_SIZE=256` on all four variants, reducing static RAM use in `sNcpRaw` by `1,792 B` and bounding each HDLC UART write to `256 B`.
- Rounded the fractional clock divider in `EUSART_BaudrateSet()` to the nearest integer. On `38.4 MHz` HFXO, `460800` baud now uses `clkdiv=1080` (`-0.20%` error instead of `+0.40%`) and `1000000` baud uses `clkdiv=360` (`-0.26%` error instead of `+1.05%`).
- Updated CSL scheduled TX to load `sli_ot_radio_interface_get_cca_threshold()` into `cslCsmaConfig.cca_threshold_dbm` so runtime CCA threshold changes apply to CSL transmissions.
- Set `WDOG0_IRQn` priority to `1` so the watchdog warning handler preempts atomic sections (priority `3`) and priority-`5` peripheral interrupts to capture crash dumps during hangs.
- Removed the redundant `memset` of `sReceiveBuffer` on every `processReceive()` call.

# SL-OPENTHREAD/3.2.0.0_GitHub-e577777c3
Pre-release built with OpenThread 3.2.0 (Thread 1.4) from Simplicity SDK 2026.12.0 and ATfE LLVM 23.1.0 LTO.

- Updated all four SONOFF Dongle Plus MG24 variants (`460800` and `1000000` baud, `no_flow` and `sw_flow`) to Simplicity SDK 2026.12.0 (`SL-OPENTHREAD/3.2.0.0_GitHub-e577777c3`, Thread 1.4).
- Interim `beta.1` pre-release for testing; firmware revision resets from `.1` to `.0`.
- Retained the Green Power RX filter fix on all variants and the bounded-wait `XON`/`XOFF` watchdog fix (50 ms continuous stall, 150 ms per-write cap) on `sw_flow` variants.
- Retained `OPENTHREAD_CONFIG_MLE_MAX_CHILDREN=64`, the `WDOG0` hardware watchdog with crash dumps, and doubled UART/radio buffers with `6 dBm` actual boot TX power on `1000000` variants.

# SL-OPENTHREAD/3.1.2.1_GitHub-fb274efe6
Increased the maximum number of Thread child devices from 10 to 64 across all SONOFF Dongle Plus MG24 variants (matching upstream Nabu Casa #273).

- Increased `OPENTHREAD_CONFIG_MLE_MAX_CHILDREN` from 10 to 64 on all four SONOFF Dongle Plus MG24 variants (`460800`/`1000000` × `no_flow`/`sw_flow`).
- Synced build tooling with upstream Nabu Casa (`version_overrides.openthread_revision` support).

# SL-OPENTHREAD/3.1.2.0_GitHub-fb274efe6
Built with OpenThread 3.1.2 from Simplicity SDK 2026.6.2 and ATfE LLVM 23.1.0 LTO, adding no-flow and bounded-wait SW-flow SONOFF Dongle Plus MG24 variants.

- Updated to Simplicity SDK 2026.6.2 (OpenThread 3.1.2.0) built with ATfE LLVM 23.1.0 (`-O2` + `-flto=full`).
- Added four SONOFF Dongle Plus MG24 OpenThread RCP variants: `460800` and `1000000` baud in both `no_flow` and `sw_flow` (`XON`/`XOFF`) configurations (`460800` `no_flow` recommended for unpatched OTBR).
- Doubled UART and radio RX buffers on `1000000` variants (`8192 B` NCP TX, `1024 B` VCOM RX, `32` radio RX buffers; `460800` variants use ZBT-2 sizes: `4096 B` / `512 B` / `16`) and set `OPENTHREAD_CONFIG_DEFAULT_TRANSMIT_POWER=7` on `1000000` variants so MG24 PA quantization lands on `6.0 dBm` actual output (`6 dBm` in `ot-ctl txpower`).
- On `sw_flow` variants only, added a `sl_sleeptimer`-bounded wait (50 ms continuous stall, 150 ms max from the first XOFF stall in a write call) in `sl_iostream_uart.c` paired with `uart_tx_drop_on_timeout.patch` so held or oscillating XOFF cannot starve the bare-metal superloop and trigger a watchdog reset (`no_flow` variants omit both UART TX timeout patches).

# SL-OPENTHREAD/3.1.1.1_GitHub-fb274efe6
Increased the maximum number of Thread child devices and reduced radio interruptions on ZBT-2.

- Increased the maximum number of Thread child devices from 10 to 64.
- LED updates, tilt sensor reads, and the reset button are now handled outside of interrupts, so they no longer delay radio events (ZBT-2).

# SL-OPENTHREAD/3.1.1.0_GitHub-fb274efe6
Built with OpenThread 3.1.0 from Simplicity SDK 2026.6.1, adding automatic recovery from firmware stalls and fixing serial link lockups.

- Built with OpenThread 3.1.0 from Simplicity SDK 2026.6.0, up from Simplicity SDK 2025.6.2.
- Added a watchdog that resets the adapter if the firmware gets stuck.
- Fixed the serial link locking up when the host stopped reading while hardware flow control was enabled (ZBT-1 and Yellow). Transmits now give up after a short bounded wait and drop the byte, so the adapter keeps running and the host can recover.
- Doubled the host transmit buffer from 2048 to 4096 bytes, reducing dropped frames when a burst of network traffic arrives at once.
- Fixed a Green Power packet filter that misclassified zero-payload frames by reading past the end of the frame.

# SL-OPENTHREAD/3.1.0.0_GitHub-fb274efe6
Built with OpenThread 3.1.0 from Simplicity SDK 2026.6.0, adding automatic recovery from firmware stalls and fixing serial link lockups.

# SL-OPENTHREAD/3.0.2.0_GitHub-61e43cffb
Built with OpenThread 3.0.2 from Simplicity SDK 2025.12.3.

# SL-OPENTHREAD/2.7.2.0_GitHub-fb0446f53
Built with Simplicity SDK 2025.6.2.

# 2.4.7.0_GitHub-fb0446f53
Built with Gecko SDK 4.5.0.

# 2.4.6.0_GitHub-bdb394eb3
Built with Gecko SDK 4.4.6.

# SL-OPENTHREAD/2.4.4.0_GitHub-7074a43e4
Initial release with the new firmware builder. This firmware is identical to the firmware bundled with the OpenThread Border Router addon.
