# ry-dashboard

**Version 1.7.0** · [Changelog](CHANGELOG.md)

Read-only terminal monitor for the CachyOS profile [ry-install](https://github.com/ryanmusante/ry-install) deploys on the Beelink GTR9 Pro (Ryzen AI Max+ 395 / gfx1151 / Strix Halo). `ry-dashboard.bash` reads sysfs, `/proc`, and `systemctl` on a timer and paints six panels, coloring each live value against the tunable [ry-install](https://github.com/ryanmusante/ry-install) actually deploys — a glance at profile state between runs, not a substitute for [ry-verify](https://github.com/ryanmusante/ry-verify), which is the audit.

## Quick Start

> [!WARNING]
> Run as your normal user — the dashboard never needs `sudo` and writes nothing outside its own log directory. Meet [Requirements](#requirements) first.

```bash
git clone https://github.com/ryanmusante/ry-dashboard.git
cd ry-dashboard
install -Dm755 ry-dashboard.bash ~/.local/bin/ry-dashboard
ry-dashboard
```

The overview grid opens on launch; `1`-`6` expand a panel and `q` quits — see [Keybinds](#keybinds).

## Requirements

`ry-dashboard.bash` gates bash, the tools, both tty ends, the alternate screen, the 60x20 floor, and the CPU match at preflight and exits `3` on the first that fails; the deployed profile, the UTF-8 locale, and the normal-user rule are not checked.

| Requirement | Detail |
|---|---|
| OS | Linux with sysfs; CachyOS with the [ry-install](https://github.com/ryanmusante/ry-install) profile deployed |
| Shell | bash 5.0 or newer |
| Terminal | at least 60x20, `TERM` with an alternate screen (`smcup`), a UTF-8 locale |
| Hardware | CPU matching `Ryzen AI Max` — bypass via [Environment Overrides](#environment-overrides) |
| Privileges | normal user; no `sudo`, no writes outside the log directory |
| Tools | GNU coreutils (`stty`, `df`, `date`), `tput` (ncurses), `findmnt` (util-linux), `awk`, `sed` |

Optional and degraded gracefully when absent: `systemctl` blanks the Systemd panel, `systemd-analyze` leaves its boot time at `?`, `journalctl` drops the recent-errors block, `iw` drops the Wi-Fi band, channel, and power-save readouts and the signal of a Wi-Fi 7 MLO link, `ip` (iproute2) blanks the IP address, and a missing GPU blanks the GPU panel. The GPU is discovered, not gated — an absent one is not a preflight failure.

## Usage

The bare invocation is the overview grid at a 2-second refresh. `--panel <0-6>` opens straight into an expanded panel and `--interval <1-10>` sets the tick. `--log` starts CSV logging, `--json` switches that to JSONL. `--` ends the options; a positional argument or an unknown option exits `2`. `--help` (`-h`) and `--version` (`-v`) print to stdout and exit; the TUI itself paints stdout, and every diagnostic goes to stderr.

| Flag | Effect |
|---|---|
| `-i, --interval SEC` | refresh interval, `1`-`10`, default `2` |
| `-p, --panel NUM` | start panel, `0`-`6`, default `0` (overview) |
| `-l, --log [PATH]` | enable logging; bare form uses the default path |
| `--json` | log JSONL instead of CSV |
| `--no-color` | disable colored output |
| `-v, --version` | print `v1.7.0` and exit |
| `-h, --help` | print help and exit |

## Exit Codes

`ry-dashboard.bash` exits `0 1 2 3` — the same domain `ry-install.fish` and `ry-verify.fish` use for their shared codes.

| Code | Meaning |
|---|---|
| `0` | OK — clean quit |
| `1` | a runtime failure; the terminal could not be taken over |
| `2` | bad arguments, a positional argument, an out-of-range value |
| `3` | preflight — old bash, a missing tool, no tty, no alternate screen, terminal below 60x20, CPU gate mismatch |

`INT`, `TERM`, and `HUP` exit `128+N` — `130`, `143`, and `129` — the signal convention `ry-install.fish` and `ry-verify.fish` certify.

## Environment Overrides

| Variable | Effect |
|---|---|
| `RY_INSTALL_SKIP_HARDWARE_CHECK=1` | bypass the `EXPECT_CPU_MATCH` hard-fail, the same knob the pair reads |
| `NO_COLOR` | disable colored output when set to a non-empty value ([no-color.org](https://no-color.org)) |
| `TERM=dumb` | disables color independently of `NO_COLOR`, and fails the alternate-screen gate |
| `XDG_DATA_HOME` | log directory root when absolute, else `~/.local/share` |

## Panels

Six panels, two per row in the overview grid, each expandable. `d` toggles the detail block inside an expanded panel. Below 80 columns a grid line longer than its half is clipped at the panel edge — the expanded panel carries the full line — and the status bar drops its lowest-priority fields, network rates first, rather than overrunning the last column. The header drops the clock, then the title, before it clips the panel strip, and keeps `●REC` while logging.

| Panel | Sources | Profile readouts |
|---|---|---|
| CPU | `/proc/stat`, `cpufreq`, `k10temp` | scaling driver, governor, EPP, boost |
| GPU | `/sys/class/drm/card*/device/`, `amdgpu` hwmon | DPM level |
| Network | `/proc/net/route`, `/sys/class/net/*/statistics/`, `/proc/net/wireless`, `ip`, `iw` | Wi-Fi power save |
| Storage | `df`, `findmnt`, `/proc/diskstats`, `/sys/block/*/queue/` | fstab options, NVMe scheduler |
| Systemd | `systemctl`, `systemd-analyze`, `journalctl` | enabled and masked unit tallies, refreshed every 5th tick |
| Thermal | `k10temp` and `amdgpu` hwmon | `Tctl` against TjMax, `PPT` draw against the BIOS ceiling |

Every hwmon path is discovered by name, never by index, so a reshuffle across boots cannot point a readout at the wrong sensor. The GPU is found by AMD vendor ID `0x1002`, and its `amdgpu` hwmon is the one under that card's PCI device, so a second AMD GPU cannot answer for it. Temperature and power channels resolve by their `_label`: Strix Halo `k10temp` exposes `Tctl` alone, other parts add `Tccd1`-`Tccd16` and a few early Ryzen and Threadripper parts `Tdie`, and the CPU and Thermal panels list whatever is present under those names. On gfx1151 `amdgpu` hides the fan, the power cap, and the junction and memory temperatures, so those readouts are omitted rather than shown as `0`; the socket draw it does export is labeled `PPT`, the power the BIOS ceiling caps. The CPU count and the per-core rows follow `/sys/devices/system/cpu/online`, so an exported `OMP_NUM_THREADS` or a `taskset` affinity, both of which `nproc` obeys, cannot shrink them.

The Network panel follows the interface of the lowest-metric default route, re-read every tick, and falls back to the first link with carrier that is not a bridge or tap, so a libvirt bridge or tap never stands in for the uplink. Only a `0.0.0.0/0` route on a real device counts, so a VPN's `0.0.0.0/1` half or an `unreachable` default cannot claim the panel. The Wi-Fi signal reads `/proc/net/wireless` and falls back to `iw dev link`, because cfg80211 reports no level there for a Wi-Fi 7 MLO link. Rates and sizes are 1024-based: KiB/s, MiB/s, MiB, GiB.

### Keybinds

| Key | Action |
|---|---|
| `1`-`6` | expand a panel; press again or `Esc` to return |
| `0` | return to the overview grid |
| `d` | toggle the detail block in an expanded panel |
| `l` | toggle logging on and off |
| `r` | force an immediate refresh |
| `+` / `-` | adjust the refresh interval |
| `q` / `Ctrl-C` | quit |
| `Ctrl-Z` | suspend with the terminal restored; `fg` resumes |

## Profile Baseline

> [!CAUTION]
> The values below are carried verbatim from the `ry-install.fish` / `ry-verify.fish` pair 7.302.0. Bump this repo whenever the deployed tunables change, or the dashboard colors correct state as drift. `PROFILE_VERSION` at the top of the script names the release it tracks.

A green readout means the live value equals what [ry-install](https://github.com/ryanmusante/ry-install) deploys; a yellow value or a red count means it does not. The dashboard only reports — re-run `ry-install.fish` to converge, and [ry-verify](https://github.com/ryanmusante/ry-verify) for the authoritative check.

| Script key | Declared in | Source key | Value |
|---|---|---|---|
| `EXPECT_SCALING_DRIVER` | ry-verify | `EXPECTED_SCALING_DRIVER` | `amd-pstate-epp` |
| `EXPECT_GOVERNOR` | both | `CPUPOWER_GOVERNOR` | `powersave` |
| `EXPECT_EPP` | both | `EPP_PREFERENCE` | `performance` |
| `EXPECT_CPU_BOOST` | ry-verify | `cpufreq/boost` | `on` (sysfs `1`) |
| `EXPECT_GPU_DPM` | both | `GPU_DPM_LEVEL` | `high` |
| `EXPECT_IO_SCHED` | both | `99-ry-perf.rules` | `none` |
| `EXPECT_WIFI_POWERSAVE` | both | `NM_WIFI_POWERSAVE` | `2`, which `iw` reports as `off` |
| `EXPECT_FSTAB_OPTS` | both | fstab rewrite | `noatime`, `lazytime`, `commit=10` |
| `EXPECT_SERVICES` | both | `EXPECTED_SERVICES` | 5 units expected active; `nftables.service`, a oneshot that reads inactive after a clean load, counts when enabled and its last run exited `0` |
| `EXPECT_MASK` | both | `MASK` | 11 units expected masked |
| `EXPECT_CPU_MATCH` | both | `EXPECTED_CPU_MATCH` | `Ryzen AI Max` |
| `BIOS_PPT_CEILING` | — | BIOS | `85` W flat SPL/fPPT/sPPT |
| `BIOS_TJMAX` | — | BIOS | `90` °C |

All five sleep, suspend, and hibernate targets sit in `MASK`, so this host has no resume path — a masked `suspend.target` is expected state, not a fault.

## Logging

Logging is off by default. `--log` writes one row per refresh tick; `l` toggles it live.

| Property | Detail |
|---|---|
| Path | `$XDG_DATA_HOME/ry-dashboard/YYYY-MM-DD-PID.csv` |
| Mode | `0600`, written under `umask 0177`; the directory is `0700` |
| CSV columns | `timestamp,cpu_freq_avg,cpu_temp,cpu_load,gpu_sclk,gpu_temp,gpu_busy,gpu_power,net_rx_rate,net_tx_rate,stor_root_pct,sys_failed,therm_package,therm_fan,therm_tdp` |
| JSONL | one object per line keyed by the CSV column names, via `--json` |

The PID in the filename keeps two concurrent instances from interleaving rows into one file. `gpu_power` is `amdgpu` `power1`, the socket (`PPT`) draw on an APU. `therm_package` repeats `cpu_temp` — both read `k10temp` `Tctl`. `therm_fan` and `therm_tdp` log `0` on gfx1151, where `amdgpu` exports neither `fan1_input` nor `power1_cap`; the columns stay so existing logs keep their shape. A write that fails mid-run, such as a removed log directory or a full disk, stops logging with a footer note; the dashboard keeps running.

## Safety and Reliability

**Read-only** — the dashboard opens sysfs and `/proc` for reading, calls `systemctl` only in query subcommands, and writes nothing but its own log file.

**Terminal restore** — `tput smcup` takes the alternate screen and the `EXIT`, `INT`, `TERM`, and `HUP` traps restore the screen, cursor, line wrap, and the `stty` settings saved at setup. Preflight probes the alternate screen without emitting it, so a failed gate leaves the terminal untouched and needs no restore. `Ctrl-Z` restores the terminal before the dashboard stops and retakes it on `fg`. A diagnostic raised while the dashboard owns the screen, such as a log file it cannot create after `l`, shows in the footer until the next key and prints to stderr again once the terminal is restored.

**Clock** — the refresh cadence and the rate windows run on the boot clock (`/proc/uptime`), so a wall-clock step from NTP or `date -s` cannot stall the refresh; log timestamps stay wall-clock.

**Exit status** — the `EXIT` trap preserves the status the script is exiting with rather than forcing `0`, and a signal exits `128+N`, so a wrapper script can tell a clean quit from an interrupt.

**Graceful degradation** — a missing GPU, `iw`, `systemctl`, or `journalctl` blanks the affected readout instead of failing the run, and a sensor node the driver hides is left out of its panel rather than read as `0`.

**Resize** — `SIGWINCH` re-reads the terminal size and forces a redraw.

## Troubleshooting

**Exits `3` immediately** — bash is older than 5.0, a required tool is missing, stdin or stdout is not a terminal, `TERM` has no alternate screen, the terminal is below 60x20, or the CPU does not match `Ryzen AI Max`. The message names which gate failed.

**Everything reads `0` or `?`** — the `k10temp` and `amdgpu` hwmon nodes were not found. `sensors` (from `lm_sensors`) lists what the kernel exposes; the names must read `k10temp` and `amdgpu`.

**Overview lines end mid-word** — the terminal is narrower than 80 columns, so each grid panel clips at its edge. Expand the panel (`1`-`6`) for the full line.

**The Thermal panel shows no fan or cap line** — expected on gfx1151, where `amdgpu` hides `fan1_input` and `power1_cap`. The headroom readout is the `PPT` draw against the 85 W BIOS ceiling; the lines appear on a part that exports the nodes.

**Profile counts are red after a fresh install** — `ry-install.fish` enables and masks with `--now`, so a red count is a unit whose start failed or did not run, which its run summary names and which starts at the next boot once fixed, or a mask it withheld, such as `ufw.service` while the nftables default-deny is unconfirmed — re-run `ry-install.fish` for that one. The tally refreshes every 5th tick; expand the Systemd panel (`5`) for the unit names, then confirm with [ry-verify](https://github.com/ryanmusante/ry-verify).

**Mount options read `0/3`** — the panel reads the live mount, and `ry-install.fish` rewrites `/etc/fstab` without remounting, so the options land at the next boot. Reboot; if they still read missing, the rewrite was not applied or was reverted — re-run `ry-install.fish`. The dashboard never repairs anything itself.

**Wi-Fi band and channel blank** — `iw` is absent or the interface is wired. Without `iw` the signal comes from `/proc/net/wireless` alone, which carries no level for a Wi-Fi 7 MLO link, so such a link reads `?`.

## Contributing

Questions and bug reports: [GitHub issues](https://github.com/ryanmusante/ry-dashboard/issues). Single-host scope — open an issue before a PR.

## License

MIT — see [LICENSE](LICENSE).
