# ry-dashboard

**Version 1.8.0** · [Changelog](CHANGELOG.md)

Read-only terminal monitor for the CachyOS profile on the Beelink GTR9 Pro (Ryzen AI Max+ 395, Radeon 8060S, gfx1151). Six panels show current measurements and selected settings from `ry-install`. Run `ry-verify` for its full managed-file and runtime audit. The dashboard runs under Bash and can be launched directly from fish.

## Quick start

From the extracted project directory, run as your normal user.

```fish
./ry-dashboard.bash --version
./ry-dashboard.bash
```

To install this copy in your user bin directory, run the following command. Run `ry-dashboard` by name if that directory is on your `PATH`.

```fish
install -Dm755 ry-dashboard.bash ~/.local/bin/ry-dashboard
```

The overview starts at a two-second interval. Press `1` through `6` to expand a panel, `d` for details, `j` or `k` to scroll, and `q` to quit. The first sample establishes a baseline for CPU load and transfer rates. Those values appear after a second usable sample.

## Requirements

| Requirement | Detail |
|---|---|
| System | Linux with mounted procfs and sysfs. Profile comparisons target the GTR9 Pro running the default CachyOS profile. |
| Shell | Bash 5 or newer, invoked by the script's shebang. Execute the file directly. |
| Terminal | Interactive stdin and stdout, a terminal type with alternate-screen enter and exit capabilities, and at least 60 columns × 20 rows at startup. ASCII layout is available in the C locale. |
| Required commands | GNU coreutils (`stty`, `df`, `date`, `readlink`, `timeout`), ncurses `tput`, util-linux `findmnt`, and `awk`. Help uses `cat`. |
| Optional commands | `ip` for IPv4 addresses, `iw` for Wi-Fi data, `systemctl` for units, `systemd-analyze` for boot time, `journalctl` for recent visible errors, and `nft` for the input-chain policy when the current user can read it. |
| Logging | Also uses `flock`, `mkdir`, `mktemp`, `stat` and `tail`. The monitor can run with logging off when recording is unavailable. |

The hardware gate matches `Ryzen AI Max` in the CPU model, ignoring case. Set `RY_INSTALL_SKIP_HARDWARE_CHECK=1` to inspect another host. Its readings are local measurements; the configured expectations still describe the GTR9 Pro profile. The dashboard never invokes `sudo`.

## Usage

| Flag | Effect |
|---|---|
| `-i, --interval SEC` | Refresh every 1–10 seconds. Default 2. |
| `-p, --panel NUM` | Start on the overview (`0`) or an expanded panel (`1`–`6`). |
| `-l, --log [PATH]` | Start recording. Omit the path for a private, uniquely named default log. |
| `--json` | Choose JSON Lines for a recording started with `--log` or the `l` key. By itself this flag selects the format for a future recording. |
| `--no-color` | Disable color. A nonempty `NO_COLOR` has the same effect. |
| `-v, --version` | Print `v1.8.0`. |
| `-h, --help` | Print usage. |
| `--` | End option parsing. Positional arguments are rejected. |

Example using fish from the extracted directory, with an expanded Systemd panel and a private JSONL recording.

```fish
./ry-dashboard.bash --panel 5 --interval 2 --log --json
```

| Key | Action |
|---|---|
| `1`–`6` | Open CPU, GPU, Network, Storage, Systemd or Thermal. Press the selected number again to return. |
| `0` or `Esc` | Return to the overview. |
| `d` | Toggle an expanded panel's detail block. |
| `j` / `k` | Scroll an expanded panel down/up one row. The footer shows the offset when more rows are available. |
| `l` | Start or stop recording. The header shows `REC` while recording. |
| `r` | Take a new sample immediately, including hardware discovery and the unit tally. |
| `+` / `-` | Increase/decrease the interval within 1–10 seconds. |
| `q` | Quit normally. |
| `Ctrl-C` | Interrupt and restore the terminal. |
| `Ctrl-Z` | Suspend with terminal settings restored. Resume with the shell's `fg`. |

The overview clips text at each panel boundary. The status bar gives system failures and the profile tally first, followed by CPU, GPU and network rates as space allows. If the terminal shrinks below 60×20 during a run, enlarge it to restore the panels. Diagnostic and detail text from outside the dashboard is escaped where needed to keep it on screen as text.

## Profile baseline

The December 7, 2026 audit compared the defaults in both version **7.309.0** scripts. The links below identify the exact revisions used. A local edit to either Fish script can change its expectations.

| Companion | Revision |
|---|---|
| ry-install | [72389257f3cfd604e6fa9fac1d21f36bb1002561](https://github.com/ryanmusante/ry-install/blob/72389257f3cfd604e6fa9fac1d21f36bb1002561/ry-install.fish) |
| ry-verify | [39caf4042bb16fd809f4f6ac4b010eb63b87f3b4](https://github.com/ryanmusante/ry-verify/blob/39caf4042bb16fd809f4f6ac4b010eb63b87f3b4/ry-verify.fish) |

| Readout | Expected default | Interpretation |
|---|---|---|
| CPU driver, governor, EPP | `amd-pstate-epp`, `powersave`, `performance` | Compare readable settings across online logical CPUs. Different readings show `mixed`. A partial reading adds `(partial)`, including when readable CPUs differ. |
| CPU boost | `on` | The global cpufreq boost node reports `1`. |
| GPU DPM | `high` | Read the selected AMD device's live performance level. |
| NVMe scheduler | `none` | Compare the scheduler of the resolved root disk when it is an NVMe namespace. A mapped root reports the mapped device's statistics. |
| Root ext4 options | `noatime`, `lazytime`, `commit=10` | Report missing settings, conflicting atime options, `defaults`, duplicate `commit=` entries and malformed options in the root fstab entry. The live tally counts configured settings. It displays `?` when the entry cannot be retrieved. |
| Wi-Fi power save | NetworkManager `wifi.powersave=2`, live `off` | Compare the selected interface only when `iw dev … link` confirms a station association. |
| Services and masks | Five service/timer entries, eleven mask entries | Check applicable unit-file and runtime states. The expanded panel gives the reason for each exception. |
| Firmware references | 85 W flat SPL/fPPT/sPPT, 90 °C TjMax | These are the settings in the installer's [BIOS guidance](https://github.com/ryanmusante/ry-install/blob/72389257f3cfd604e6fa9fac1d21f36bb1002561/README.md#bios). The dashboard does not read firmware setup. |

### Reading the panels

- **CPU** follows the online CPU list and labels `k10temp` channels individually. When the driver omits `temp1_label`, the documented `k10temp/temp1_input` channel still supplies `Tctl`. Frequency averages use available readings. Load uses deltas from the first eight CPU-time counters in `/proc/stat`, including idle and I/O wait as idle time. `d` opens the logical-CPU table.
- **GPU** prefers the target Strix Halo PCI device (`1002:1586`). It can display another AMD card as a fallback. The card's own hwmon supplies readings. The dashboard uses the starred DPM clock or its hwmon frequency fallback.
- **Network** follows the lowest-metric usable IPv4 default route. Without one, it prefers a carrier interface outside bridge/tun devices and can fall back to another non-loopback interface. A route change or counter reset starts a fresh rate window. Wi-Fi displays the station or multi-link device (MLD) signal from `iw link` and the first channel reported by `iw info`. On Wi-Fi 7 the signal can describe the MLD while the channel describes one link. The legacy wireless signal is a fallback when available.
- **Storage** reads root capacity with `df`, mount identity with `findmnt`, and device-wide I/O from the resolved block device. A partition uses its parent disk. A root with no block-device mapping, such as overlayfs, still has filesystem capacity data.
- **Systemd** queries the system manager. Failed-unit and active-timer counts refresh per sample. A batched unit-property query normally runs every fifth sample. The detailed panel requests up to five error-priority entries visible to the current user from this boot and the last five minutes.
- **Thermal** shows CPU `Tctl`, other available `k10temp` channels, the selected GPU sensor, and exported power, fan and cap readings. Only a power reading explicitly labeled `PPT` on the target device is compared with the 85 W reference. An unlabeled channel is shown as `Power`. GPU temperatures are displayed as measurements. A missing sensor appears as `?`.

### Interpreting unit counts

The service group contains `fstrim.timer`, `NetworkManager.service`, `cpupower.service`, `nftables.service` and `bluetooth.service`. A normal service must be persistently enabled and active, reloading or refreshing. A missing optional unit is listed as inapplicable. An enabled, inactive Bluetooth service with no controller directory is also inapplicable.

The nftables oneshot may finish inactive. A confirmed result requires persistent enablement and a readable live `inet filter input` base chain with a drop policy. A denied query or missing `nft` leaves the policy unverified. An observed different policy is a mismatch. Use the companion verifier for the full firewall checks.

The mask group covers `ananicy-cpp.service`, `power-profiles-daemon.service`, `NetworkManager-wait-online.service`, both Avahi units, `ufw.service`, and five sleep-related targets. The dashboard checks the persistent mask and runtime state. A missing, stopped unit is inapplicable. A running unit with a mask still requires attention.

The fraction counts confirmed entries over applicable entries. An unverified entry stays in the denominator and is identified separately. Inapplicable entries are excluded. Green means every applicable check was confirmed. Yellow indicates that missing evidence can account for the shortfall. Red indicates at least one observed mismatch. A dashboard exit code describes the monitor process; use the verifier for its drift exit status.

## Logging

Recordings use `$XDG_DATA_HOME/ry-dashboard/YYYY-MM-DD-PID-RANDOM.csv` or `.jsonl`. A relative or unset `XDG_DATA_HOME` falls back to `~/.local/share`. New default directories are private (`0700`) and new files use `0600`. An explicit path uses its existing parent directory. Before appending, the dashboard checks the CSV header or first JSONL record and the final newline. One dashboard holds the write lock while recording. Use a regular file you own, mode `0600`, with one hard link.

Both formats retain the same 15 fields in this order.

```text
timestamp,cpu_freq_avg,cpu_temp,cpu_load,gpu_sclk,gpu_temp,gpu_busy,gpu_power,net_rx_rate,net_tx_rate,stor_root_pct,sys_failed,therm_package,therm_fan,therm_tdp
```

| Fields | Units and meaning |
|---|---|
| `timestamp` | Local ISO 8601 timestamp with UTC offset. Sample and rate intervals use an elapsed-time clock. |
| `cpu_freq_avg`, `gpu_sclk` | MHz. |
| `cpu_temp`, `therm_package`, `gpu_temp` | Whole °C. The first two both carry the CPU `Tctl` reading. |
| `cpu_load`, `gpu_busy`, `stor_root_pct` | Whole percent. CPU load averages valid online logical-CPU samples. |
| `gpu_power`, `therm_tdp` | Whole watts. The legacy `therm_tdp` field records the exported power cap. On the target APU, `gpu_power` is the socket PPT reading. |
| `net_rx_rate`, `net_tx_rate` | KiB/s on the selected interface. |
| `sys_failed` | Count of failed units reported by the system manager. |
| `therm_fan` | Reported fan speed in RPM. |

**Log compatibility from 1.8.0.** Unavailable numbers are empty CSV fields or JSON `null`. A measured zero remains numeric zero. Earlier releases used zero for several unavailable readings. Readers of mixed-version archives should account for that difference. Removing, replacing, truncating or externally extending a recording stops further writes. A change to its permissions or link count also stops recording. Write failures, including a file-size limit, leave the monitor running.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | Normal quit. |
| `1` | Runtime failure, including terminal setup failure or an unsuccessful help/version write. |
| `2` | Invalid arguments or an attempt to source the script. |
| `3` | A failed startup check, such as an unsupported Bash, missing tool, unsuitable terminal, or CPU mismatch. |
| `129`, `130`, `143` | SIGHUP, SIGINT, SIGTERM, respectively. |

## Troubleshooting

- **A reading is `?`.** Look at its source. A missing GPU node, absent optional tool, failed manager query or first rate interval can each explain the result. A second sample resolves a new baseline if the counters are readable.
- **Only some mount options are active.** Open Storage (`4`). Compare the separate fstab and live-mount details. The installer writes fstab; a newly configured option can first appear on the live root after reboot.
- **The profile count is short.** Open Systemd (`5`) and scroll through the named exceptions. `r` refreshes the tally. An unreadable nftables policy is common for an ordinary account.
- **Logging stops.** Read the footer or the diagnostic printed when the terminal is restored. Check the path, mode, free space, file format and whether a second dashboard is recording there.

## Verification

Run from the extracted project directory. The syntax check is silent on success. The two following commands confirm the dashboard release and its embedded companion baseline.

```fish
bash -n ry-dashboard.bash
./ry-dashboard.bash --version
./ry-dashboard.bash --help | string match '*Profile baseline*'
```

```text
v1.8.0
Profile baseline: ry-install/ry-verify 7.309.0
```

On the GTR9 Pro, these read-only commands provide independent comparisons for the CPU, Storage and Systemd panels. The first command lists the online logical CPUs. The next two show the configured and active root mount. The last shows the manager's raw unit properties. An ordinary account may lack permission to inspect the separate live nftables policy.

```fish
cat /sys/devices/system/cpu/online
findmnt --fstab --mountpoint / --output TARGET,SOURCE,FSTYPE,OPTIONS
findmnt --target / --output TARGET,SOURCE,FSTYPE,MAJ:MIN,OPTIONS
systemctl show --property=Id,LoadState,ActiveState,UnitFileState -- fstrim.timer cpupower.service nftables.service
```

## Contributing

The target is a single host profile. Discuss changes or report an issue in the [dashboard repository](https://github.com/ryanmusante/ry-dashboard/issues).

## License

[MIT](LICENSE).
