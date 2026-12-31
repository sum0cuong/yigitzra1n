# yigitzra1n (v6.1.5 Linux Fork)

A personal, self-contained fork of **yigitzra1n v6.1.5** optimized for **Linux x86_64** stability when installing and tether-booting **iOS 18.7.12 on iPhone 7 Plus (D111AP / A10)** — with auto-update and telemetry permanently removed.

## Key Changes from Upstream

- **`turdusra1n` (`liteusb-linux`) Default Linux Backend:** Bundles `tools/host_bin/linux-x86_64/turdusra1n` and uses it by default on Linux for both Stage 1 direct PongoOS (`-T -E`) and LLB boot chains (`-t <llb.img4> -E`), avoiding Intel xHCI USB timing timeouts caused by `openra1n`/`palera1n` over standard `libusb`.
- **Automatic Fallback & Toggle:** Automatically falls back to the legacy `openra1n`/`palera1n` chain if `turdusra1n` fails, or can be explicitly disabled with `YIGITZRA1N_NO_TURDUSRA1N=1`.
- **Auto-Update Permanently Disabled:** Enforces `NO_UPDATE=1`, ships `.no_auto_update`, and stubs out `scripts/self_update.py`, CLI startup updates, and the GUI background updater so local fixes are never overwritten.
- **Telemetry & Error Reporting Disabled:** Enforces `YIGITZRA1N_NO_TELEMETRY=1` across CLI and GUI; no logs, error reports, or `client_id` payloads are sent to upstream servers.
- **Linux USB Conflict Guard:** When executed with `sudo` on Linux, `a10_boot.py` temporarily pauses conflicting daemons (`fwupd`, `fwupd-refresh.timer`, `ModemManager`, `usbmuxd`) and sets `usbcore.autosuspend=-1`, restoring original state automatically on exit.
- **Safer APNonce / TSS Handling & Offline Resilience:** Only reads live `NONC` from Recovery mode (preventing random SecureROM DFU nonces from overwriting valid `im4m` tickets), reuses cached sibling `boot_tools`, adds IPv4 (`curl -4`) fallback on DNS failures, and skips unnecessary downloads during Linux `boot`.

## Requirements (Linux)

- Native Linux x86_64 host (WSL2 and Windows/macOS VMs are **not** recommended due to USB passthrough timing latency).
- **USB-A to Lightning** cable connected directly to a motherboard/laptop USB-A port (avoid USB-C to Lightning cables and daisy-chained USB hubs).
- Standard dependencies handled by `prepare` (`python3`, `curl`, `clang`, `libusb-1.0`, `usbmuxd`, etc.).

## Quick Start (iPhone 7 Plus · D111AP)

```bash
git clone [https://github.com/sum0cuong/yigitzra1n.git](https://github.com/sum0cuong/yigitzra1n.git)
cd yigitzra1n

# Verify local fork status (auto-update disabled)
./yigitzra1n.sh version

# 1. Prepare firmware, patched kernel/LLB, ramdisks, and overlay
sudo ./yigitzra1n.sh prepare --target d111_ios18 --force --show-errors

# 2. Install (Step 1/2 Preboot bootstrap -> Step 2/2 APFS split & iOS 18.7.12)
sudo ./yigitzra1n.sh install --target d111_ios18 --show-errors

# 3. Tethered boot into iOS 18.7.12
sudo ./yigitzra1n.sh boot --target d111_ios18 --show-errors
```

### Useful Environment Flags

| Variable | Effect |
| :--- | :--- |
| `YIGITZRA1N_NO_TURDUSRA1N=1` | Bypass `turdusra1n` and force the legacy `openra1n`/`palera1n` flow |
| `--show-errors` | Print full local Python/shell tracebacks to stderr |

## Repository Hygiene

Runtime directories (`build/`, `.cache/`, `.venv/`, `ipsw/`) and all device-specific artifacts (`im4m`, `llb.img4`, `*.log`, `*.tar`, `*.dmg`) are excluded via `.gitignore`. Never commit your `build/d111_ios18/boot/<ECID>/` folder.

## Credits & Disclaimer

- Upstream toolkit: **yigitzra1n** (`v6.1.5`).
- Linux USB / checkm8 backend: **turdus_m3rula / turdusra1n** (`liteusb-linux`).
- This is an unofficial personal fork. Do **not** report issues from this fork to the upstream yigitzra1n or turdus_m3rula developers.
