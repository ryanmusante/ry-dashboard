#!/usr/bin/env bash
# ry-dashboard v1.8.0 (2026-12-07) — CachyOS profile monitor for the Beelink GTR9 Pro (gfx1151)
# Reject sourcing before changing the caller's options, traps or umask.
if (return 0 2>/dev/null); then
    printf '%s\n' 'ry-dashboard: execute this script as a file' >&2
    return 2
fi
if [[ -z "${BASH_SOURCE[0]:-}" ]]; then
    printf '%s\n' 'ry-dashboard: execute this script as a file' >&2
    exit 2
fi
if (( BASH_VERSINFO[0] < 5 )); then
    printf '%s\n' 'ry-dashboard: Bash 5 or newer is required' >&2
    exit 3
fi
set -euo pipefail
umask 077
shopt -s extglob   # the SGR-stripping pattern in put and sb_add needs *(...)

# ── HEADER: VERSION + EXIT CODES ──
readonly VERSION="1.8.0"
readonly EXIT_OK=0 EXIT_FAIL=1 EXIT_USAGE=2 EXIT_PREFLIGHT=3

# ── PROFILE EXPECTATIONS (LOCKSTEP WITH THE ry-install PAIR) ──
# Runtime expectations from the upstream defaults. The BIOS limits are reference values.
readonly PROFILE_VERSION="7.309.0"
readonly EXPECT_SCALING_DRIVER="amd-pstate-epp"   # ry-verify EXPECTED_SCALING_DRIVER
readonly EXPECT_GOVERNOR="powersave"              # CPUPOWER_GOVERNOR
readonly EXPECT_EPP="performance"                 # EPP_PREFERENCE
readonly EXPECT_CPU_BOOST="on"                    # ry-verify asserts cpufreq/boost 1
readonly EXPECT_GPU_DPM="high"                    # GPU_DPM_LEVEL
readonly EXPECT_IO_SCHED="none"                   # 99-ry-perf.rules
readonly EXPECT_WIFI_POWERSAVE="2"                # NM_WIFI_POWERSAVE
readonly EXPECT_WIFI_PS_STATE="off"               # what iw reports under wifi.powersave=2
readonly EXPECT_CPU_MATCH="Ryzen AI Max"          # EXPECTED_CPU_MATCH
readonly BIOS_PPT_CEILING=85                      # flat SPL/fPPT/sPPT ceiling
readonly BIOS_TJMAX=90                            # TjMax
readonly -a EXPECT_FSTAB_OPTS=(noatime lazytime commit=10)
readonly -a EXPECT_SERVICES=(fstrim.timer NetworkManager.service cpupower.service nftables.service bluetooth.service)
readonly -a EXPECT_MASK=(ananicy-cpp.service power-profiles-daemon.service NetworkManager-wait-online.service avahi-daemon.service avahi-daemon.socket ufw.service sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target)

# ── DEFAULTS ──
INTERVAL=2
START_PANEL=0           # 0 = overview grid, 1-6 = expanded
LOG_ENABLED=0
LOG_PATH=""
LOG_JSON=0
LOG_FD=""
LOG_SIZE=0
USE_COLOR=1
DETAIL_LEVEL=0          # 0 = compact, 1 = detailed within an expanded panel

# ── RUNTIME STATE ──
FOCUSED_PANEL=0
PANEL_SCROLL=0
PANEL_SCROLL_MAX=0
RESIZE_PENDING=0
COLS=0
ROWS=0
NEED_REDRAW=1
LAST_COLLECT_MS=0
RUNNING=1
TERM_STTY=""
CLOCK_MS=0              # clock_ms result: milliseconds on the boot clock
TUI_ACTIVE=0            # 1 while the alternate screen is up; err queues instead of printing
ERR_QUEUE=""            # diagnostics raised under the TUI, printed after the restore
FOOTER_NOTE=""          # the newest of them, shown in the footer until the next key
PROFILE_TICK=0
PUT_EDGE=0              # last column put may paint; 0 = unclipped
CLIPPED=""              # clip_visible result
SB_OUT=""               # status bar under assembly
SB_USED=0               # its visible width so far
readonly PROFILE_EVERY=5   # refresh the unit snapshot and static boot timing every fifth sample

# ── CPU STATE ──
CLOCK_LAST_SECONDS=$SECONDS
NUMBER=""
HARDWARE_TICK=0
CPU_ONLINE_SPEC=""
declare -a CPU_IDS=()           # refreshed on CPU hotplug
declare -a PREV_CPU_IDLE=()
declare -a PREV_CPU_TOTAL=()
declare -a CPU_LOAD=()
declare -a CPU_FREQS=()
declare -a CPU_TEMPS=()
declare -a CPU_TEMP_NODES=()    # k10temp tempN_input paths, resolved once at discovery
declare -a CPU_TEMP_LABELS=()   # their tempN_label: Tctl always, Tdie and Tccd* where the part has them
CPU_FREQ_AVG=""
CPU_TEMP=""
CPU_GOVERNOR=""
CPU_DRIVER=""
CPU_EPP=""
CPU_BOOST=""
CPU_CORES=""

# ── GPU STATE ──
GPU_DRM=""
GPU_IS_STRIX=0
GPU_SCLK=""
GPU_MCLK=""
GPU_TEMP=""
GPU_BUSY=""
GPU_VRAM_USED=""
GPU_VRAM_TOTAL=""
GPU_POWER=""
GPU_DPM=""
GPU_TEMP_LABEL="edge"   # amdgpu temp1_label; junction and mem are hidden on APUs
GPU_POWER_LABEL="Power" # Only a reported PPT label is compared to the APU socket reference

# ── NETWORK STATE ──
NET_IFACE=""
NET_WIFI=0              # 1 when NET_IFACE is a cfg80211 (Wi-Fi) device
NET_IP=""
NET_RX_RATE=""
NET_TX_RATE=""
NET_WIFI_SIGNAL=""
NET_WIFI_SIGNAL_LABEL="Signal"
NET_WIFI_BAND=""
NET_WIFI_CHANNEL=""
NET_POWERSAVE=""
PREV_NET_RX=0
PREV_NET_TX=0
PREV_NET_TIME=0

# ── STORAGE STATE ──
STOR_ROOT_USED=""
STOR_ROOT_TOTAL=""
STOR_ROOT_PCT=""
STOR_FSTYPE=""
STOR_DISK=""
STOR_SCHED=""
STOR_OPTS_OK=""
STOR_OPTS_TOTAL=""
STOR_FSTAB_MISSING=""
STOR_FSTAB_ISSUES=""
STOR_OPTS_MISSING=""
STOR_IO_READ=""
STOR_IO_WRITE=""
PREV_IO_READ=0
PREV_IO_WRITE=0
PREV_IO_TIME=0

# ── SYSTEMD STATE ──
SYS_PRESENT=0
SYS_FAILED_COUNT=""
SYS_FAILED_UNITS=""
SYS_BOOT_TIME=""
SYS_TIMER_COUNT=""
SYS_JOURNAL_ERRORS=""
SYS_SVC_OK=0
SYS_SVC_TOTAL=0
SYS_SVC_UNKNOWN=0
SYS_SVC_BAD=""
SYS_MASK_OK=0
SYS_MASK_TOTAL=0
SYS_MASK_UNKNOWN=0
SYS_MASK_BAD=""

# ── THERMAL STATE ──
# amdgpu hides fan1_input on every APU and power1_cap on gfx1151, so both stay empty here
THERM_FAN=""
THERM_TDP=""

# ── HWMON DISCOVERY CACHE ──
HWMON_K10TEMP=""
HWMON_AMDGPU=""

# ── COLORS ──
C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_CYAN="" C_WHITE=""
C_BG_BLUE=""

init_colors() {
    # NO_COLOR needs a non-empty value; TERM=dumb disables independently
    if [[ -n "${NO_COLOR:-}" || "${TERM:-}" == "dumb" ]]; then
        USE_COLOR=0
    fi
    if [[ $USE_COLOR -eq 1 && -t 1 ]]; then
        C_RESET=$'\e[0m'
        C_BOLD=$'\e[1m'
        C_DIM=$'\e[2m'
        C_RED=$'\e[31m'
        C_GREEN=$'\e[32m'
        C_YELLOW=$'\e[33m'
        C_CYAN=$'\e[36m'
        C_WHITE=$'\e[37m'
        C_BG_BLUE=$'\e[44m'
    fi
    return 0
}

# ── DIAGNOSTICS: STDERR ONLY ──
# Under the TUI stderr is the alternate screen, which the next frame or the restore wipes: queue
err() {
    terminal_literal "$*"
    if (( TUI_ACTIVE == 1 )); then
        if [[ $'\n'"$ERR_QUEUE" != *$'\n'"$TERM_LITERAL"$'\n'* ]]; then
            ERR_QUEUE+="$TERM_LITERAL"$'\n'
        fi
        FOOTER_NOTE="$TERM_LITERAL"
        NEED_REDRAW=1
        return 0
    fi
    printf '%s\n' "$TERM_LITERAL" >&2
}

die() {
    local code=$1
    shift
    err "$PROG: $*"
    exit "$code"
}

# ── HELP TEXT ──
usage() {
    trap '' PIPE
    cat <<EOF || exit "$EXIT_FAIL"
Usage: $PROG [OPTIONS]

Read-only monitor for the CachyOS profile ry-install deploys on the GTR9 Pro.
Profile baseline: ry-install/ry-verify $PROFILE_VERSION

Options:
  -i, --interval SEC   Refresh interval in seconds (default: 2, range: 1-10)
  -p, --panel NUM      Start on panel 0-6 (0 = overview, default: 0)
  -l, --log [PATH]     Enable CSV logging (default path: see Files)
      --json           Use JSONL format for logging
      --no-color       Disable colored output
  --                   End of options; positional arguments are rejected
  -v, --version        Print version and exit
  -h, --help           Show this help

Keybinds:
  1-6        Expand panel (CPU/GPU/Net/Disk/Sys/Therm)
  Esc/0      Return to the overview grid
  d          Toggle detail level in an expanded panel
  j/k        Scroll an expanded panel down/up one row
  l          Toggle logging on/off
  r          Force an immediate refresh
  +/-        Adjust the refresh interval
  q/Ctrl-C   Quit
  Ctrl-Z     Suspend with the terminal restored; fg resumes

Exit codes:
  0 OK · 1 runtime failure · 2 usage · 3 preflight
  Signals exit 128+N (INT 130, TERM 143, HUP 129); -h and -v exit 1 when
  stdout cannot be written

Environment (details in README.md):
  RY_INSTALL_SKIP_HARDWARE_CHECK=1
      Skip the CPU check against EXPECT_CPU_MATCH instead of exiting 3
  NO_COLOR
      Disable color when set to a non-empty value (no-color.org)
  XDG_DATA_HOME
      Log directory root when absolute; default ~/.local/share

Files:
  Log  \$XDG_DATA_HOME/ry-dashboard/YYYY-MM-DD-PID-RANDOM.csv (or .jsonl)
EOF
    exit "$EXIT_OK"
}

# ── ARGUMENT PARSING ──
parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -i|--interval)
                [[ -n "${2:-}" ]] || die "$EXIT_USAGE" "--interval requires a value"
                [[ "$2" =~ ^([1-9]|10)$ ]] || die "$EXIT_USAGE" "--interval must be 1-10"
                INTERVAL="$2"
                shift 2 ;;
            -p|--panel)
                [[ -n "${2:-}" ]] || die "$EXIT_USAGE" "--panel requires a value"
                [[ "$2" =~ ^[0-6]$ ]] || die "$EXIT_USAGE" "--panel must be 0-6"
                START_PANEL="$2"
                shift 2 ;;
            -l|--log)
                LOG_ENABLED=1
                if [[ -n "${2:-}" && "${2:0:1}" != "-" ]]; then
                    LOG_PATH="$2"
                    shift 2
                else
                    shift
                fi ;;
            --json)     LOG_JSON=1; shift ;;
            --no-color) USE_COLOR=0; shift ;;
            -v|--version) trap '' PIPE; printf 'v%s\n' "$VERSION" || exit "$EXIT_FAIL"; exit "$EXIT_OK" ;;
            -h|--help)  usage ;;
            --)
                shift   # end of options, as in the pair: only what follows is refused
                (( $# == 0 )) || die "$EXIT_USAGE" "positional arguments are not accepted: $1"
                break ;;
            -*)         die "$EXIT_USAGE" "unknown option: $1" ;;
            *)          die "$EXIT_USAGE" "positional arguments are not accepted: $1" ;;
        esac
    done
    return 0
}

# ── HARDWARE GATE ──
# Fail closed on an unreadable model, as the pair's deploy and --check modes do
hardware_gate() {
    [[ "${RY_INSTALL_SKIP_HARDWARE_CHECK:-}" == "1" ]] && return 0
    [[ -n "$EXPECT_CPU_MATCH" ]] || return 0
    local model=""
    [[ -r /proc/cpuinfo ]] && model=$(LC_ALL=C awk -F': ' '/^model name/{print $2; exit}' /proc/cpuinfo 2>/dev/null) || model=""
    local lower_model="${model,,}" lower_match="${EXPECT_CPU_MATCH,,}"
    if [[ -z "$model" ]]; then
        err "$PROG: CPU model unreadable; expected a match for '$EXPECT_CPU_MATCH'"
    elif [[ "$lower_model" != *"$lower_match"* ]]; then
        err "$PROG: CPU '$model' does not match '$EXPECT_CPU_MATCH'"
    else
        return 0
    fi
    err "  Override (at your risk): RY_INSTALL_SKIP_HARDWARE_CHECK=1 $PROG"
    exit "$EXIT_PREFLIGHT"
}

# ── PREFLIGHT GATES ──
preflight() {
    command -v tput >/dev/null 2>&1 || die "$EXIT_PREFLIGHT" "tput not found (install ncurses)"
    local tool
    for tool in stty df date findmnt readlink awk timeout; do
        command -v "$tool" >/dev/null 2>&1 || die "$EXIT_PREFLIGHT" "$tool not found"
    done
    [[ -t 0 ]] || die "$EXIT_PREFLIGHT" "stdin is not a terminal"
    [[ -t 1 ]] || die "$EXIT_PREFLIGHT" "stdout is not a terminal"
    # Probe the capability without emitting it — a TERM without it cannot host the TUI
    tput smcup >/dev/null 2>&1 || die "$EXIT_PREFLIGHT" "TERM=${TERM:-unset} has no alternate screen"
    tput rmcup >/dev/null 2>&1 || die "$EXIT_PREFLIGHT" "terminal cannot restore the main screen"
    update_term_size
    (( COLS >= 60 && ROWS >= 20 )) \
        || die "$EXIT_PREFLIGHT" "terminal too small (need 60x20, have ${COLS}x${ROWS})"
    hardware_gate
    return 0
}

# ── TERMINAL SETUP + TEARDOWN ──
term_setup() {
    TERM_STTY=$(stty -g 2>/dev/null) || die "$EXIT_FAIL" "cannot save terminal settings"
    TUI_ACTIVE=1
    tput smcup || die "$EXIT_FAIL" "cannot switch to the alternate screen"
    tput civis 2>/dev/null || true
    stty -echo -icanon min 1 time 0 susp undef || die "$EXIT_FAIL" "cannot set terminal input mode"
    printf '\e[?7l'
}

term_restore() {
    (( TUI_ACTIVE )) || return 0
    stty "$TERM_STTY" 2>/dev/null || true
    { printf '\e[0m\e[?7h'; } 2>/dev/null || true
    tput cnorm 2>/dev/null || true
    tput rmcup 2>/dev/null || true
    TUI_ACTIVE=0
    if [[ -n "$ERR_QUEUE" ]]; then
        printf '%s' "$ERR_QUEUE" >&2 2>/dev/null || true
        ERR_QUEUE=""
    fi
}

update_term_size() {
    local size h w
    size=$(stty size <&1 2>/dev/null) || size=""
    read -r h w <<< "$size"
    if [[ "$h" =~ ^[1-9][0-9]{0,4}$ && "$w" =~ ^[1-9][0-9]{0,4}$ ]]; then
        ROWS=$h
        COLS=$w
    else
        COLS=$(tput cols 2>/dev/null) || COLS=0
        ROWS=$(tput lines 2>/dev/null) || ROWS=0
        [[ "$COLS" =~ ^[1-9][0-9]{0,4}$ ]] || COLS=0
        [[ "$ROWS" =~ ^[1-9][0-9]{0,4}$ ]] || ROWS=0
    fi
    NEED_REDRAW=1
}

# ── LOGGING ──
readonly -a LOG_KEYS=(cpu_freq_avg cpu_temp cpu_load gpu_sclk gpu_temp gpu_busy gpu_power
    net_rx_rate net_tx_rate stor_root_pct sys_failed therm_package therm_fan therm_tdp)

log_close() {
    if [[ -n "$LOG_FD" ]]; then exec {LOG_FD}>&-; LOG_FD=""; fi
    LOG_ENABLED=0
}

log_error() {
    log_close
    err "$PROG: $*"
}

log_init() {
    (( LOG_ENABLED )) || return 0
    local dir ext=csv tool meta header fd_path first last key pattern day
    local IFS=,
    header="timestamp,${LOG_KEYS[*]}"
    for tool in stat flock tail mktemp mkdir; do
        command -v "$tool" >/dev/null || { log_error "logging requires $tool"; return 0; }
    done
    if [[ -z "$LOG_PATH" ]]; then
        local base="${XDG_DATA_HOME:-}"
        if [[ "$base" != /* ]]; then
            [[ "${HOME:-}" == /* ]] || { log_error "logging needs an absolute HOME or XDG_DATA_HOME"; return 0; }
            base="$HOME/.local/share"
        fi
        dir="$base/ry-dashboard"
        mkdir -p -- "$dir" 2>/dev/null || { log_error "cannot create $dir"; return 0; }
        if [[ -L "$dir" || ! -d "$dir" || ! -O "$dir" || $(stat -c %a -- "$dir" 2>/dev/null) != 700 ]]; then
            log_error "default log directory must be owned by you and mode 0700: $dir"; return 0
        fi
        (( LOG_JSON )) && ext=jsonl
        day=$(date +%F) || { log_error "cannot date the log file"; return 0; }
        LOG_PATH=$(mktemp --suffix=".$ext" -- "$dir/$day-$$-XXXXXXXX" 2>/dev/null) || { log_error "cannot create log in $dir"; return 0; }
    fi
    if [[ ! -e "$LOG_PATH" && ! -L "$LOG_PATH" ]]; then
        ( set -C; : > "$LOG_PATH" ) 2>/dev/null || { log_error "cannot create $LOG_PATH"; return 0; }
    fi
    if [[ -L "$LOG_PATH" || ! -f "$LOG_PATH" || ! -O "$LOG_PATH" ]]; then
        log_error "expected an owned regular log file: $LOG_PATH"; return 0
    fi
    # Keep this descriptor for the recording. Path replacement cannot redirect a row.
    if ! { exec {LOG_FD}>> "$LOG_PATH"; } 2>/dev/null; then
        log_error "cannot open $LOG_PATH"; return 0
    fi
    fd_path="/proc/$$/fd/$LOG_FD"
    meta=$(stat -Lc '%a %h' -- "$fd_path" 2>/dev/null) || meta=""
    if [[ ! "$fd_path" -ef "$LOG_PATH" || -L "$LOG_PATH" || ! -f "$fd_path" || ! -O "$fd_path" || "$meta" != '600 1' ]]; then
        log_error "log must be a private, single-link regular file (0600): $LOG_PATH"; return 0
    fi
    if ! flock -n "$LOG_FD"; then log_error "log is locked or unavailable: $LOG_PATH"; return 0; fi
    LOG_SIZE=$(stat -Lc %s -- "$fd_path" 2>/dev/null) || { log_error "cannot measure $LOG_PATH"; return 0; }
    if (( LOG_SIZE )); then
        if ! IFS= read -r -n 2048 first < "$fd_path"; then
            log_error "cannot read a complete log header: $LOG_PATH"; return 0
        fi
        if (( LOG_JSON )); then
            pattern='^\{"timestamp":"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:[0-9]{2}"'
            for key in "${LOG_KEYS[@]}"; do pattern+=',"'$key'":(null|0|-?[1-9][0-9]*)'; done
            pattern+='\}$'
            [[ "$first" =~ $pattern ]] || { log_error "different JSONL schema: $LOG_PATH"; return 0; }
        elif [[ "$first" != "$header" ]]; then
            log_error "different CSV header: $LOG_PATH"; return 0
        fi
        last=$(tail -c 1 -- "$fd_path" && printf '.') || last=""
        [[ "$last" == $'\n.' ]] || { log_error "log ends in an incomplete row: $LOG_PATH"; return 0; }
    elif (( ! LOG_JSON )); then
        if { printf '%s\n' "$header" >&"$LOG_FD"; } 2>/dev/null; then
            LOG_SIZE=$((${#header} + 1))
        else
            log_error "cannot write CSV header: $LOG_PATH"
        fi
    fi
    return 0
}

log_row() {
    (( LOG_ENABLED )) || return 0
    if [[ -L "$LOG_PATH" || ! "$LOG_PATH" -ef "/proc/$$/fd/$LOG_FD" ]]; then
        log_error "log moved or removed: $LOG_PATH"; return 0
    fi
    local ts row i meta
    meta=$(stat -Lc '%a %h %s' -- "/proc/$$/fd/$LOG_FD" 2>/dev/null) || meta=""
    if [[ "$meta" != "600 1 $LOG_SIZE" ]]; then
        log_error "log permissions, link count or size changed: $LOG_PATH"; return 0
    fi
    ts=$(date -Iseconds) || { log_error "cannot timestamp log row"; return 0; }
    local -a fields=("$CPU_FREQ_AVG" "$CPU_TEMP" "$(cpu_load_avg)" "$GPU_SCLK" "$GPU_TEMP"
        "$GPU_BUSY" "$GPU_POWER" "$NET_RX_RATE" "$NET_TX_RATE" "$STOR_ROOT_PCT" "$SYS_FAILED_COUNT"
        "$CPU_TEMP" "$THERM_FAN" "$THERM_TDP")
    if (( LOG_JSON )); then
        row="{\"timestamp\":\"$ts\""
        for i in "${!LOG_KEYS[@]}"; do row+=",\"${LOG_KEYS[i]}\":${fields[i]:-null}"; done
        row+='}'
    else
        local IFS=,
        row="$ts,${fields[*]}"
    fi
    if { printf '%s\n' "$row" >&"$LOG_FD"; } 2>/dev/null; then
        LOG_SIZE=$(( LOG_SIZE + ${#row} + 1 ))
    else
        log_error "cannot write $LOG_PATH (recording stopped)"
    fi
    return 0
}

# ── SYSFS READS ──
read_sysfs() {
    local val
    if { IFS= read -r val < "$1"; } 2>/dev/null && [[ -n "$val" ]]; then
        printf '%s\n' "$val"
    else
        printf '%s\n' "${2-}"
    fi
}

# Export a decimal sensor value through NUMBER. Keep missing data distinct from a measured zero.
# Builtin reads keep the per-CPU frequency loop in this process.
read_number() {
    local raw divisor=${2:-1}
    NUMBER=""
    if { IFS= read -r raw < "$1"; } 2>/dev/null && [[ "$raw" =~ ^(-?)([0-9]{1,18})$ ]]; then
        [[ "${BASH_REMATCH[1]}" != - || "${3:-}" == signed ]] || return 0
        NUMBER=$(( ${BASH_REMATCH[1]}10#${BASH_REMATCH[2]} / divisor ))
    fi
    return 0
}

# ── CLOCK ──
clock_ms() {
    local up ms
    if { read -r up _ < /proc/uptime; } 2>/dev/null && [[ "$up" =~ ^([0-9]+)\.([0-9]{2})$ ]]; then
        ms=$(( 10#${BASH_REMATCH[1]} * 1000 + 10#${BASH_REMATCH[2]} * 10 ))
        if (( ms > CLOCK_MS )); then CLOCK_MS=$ms; fi
    else
        CLOCK_MS=$(( CLOCK_MS + (SECONDS - CLOCK_LAST_SECONDS) * 1000 ))
    fi
    CLOCK_LAST_SECONDS=$SECONDS
}

# ── HWMON + DRM DISCOVERY ──
find_hwmon() {
    local target="$1" path name
    for path in /sys/class/hwmon/hwmon*; do
        { IFS= read -r name < "$path/name"; } 2>/dev/null || continue
        if [[ "$name" == "$target" ]]; then
            printf '%s\n' "$path"
            return 0
        fi
    done
    return 1
}

# Refresh after CPU hotplug. Invalidate previous counters when topology changes.
cpu_ids_online() {
    local spec="" part lo hi
    local -a parts
    { IFS= read -r spec < /sys/devices/system/cpu/online; } 2>/dev/null || spec=""
    if [[ -z "$spec" && -r /proc/stat ]]; then
        local name
        while read -r name _; do
            [[ "$name" == cpu ]] && continue
            [[ "$name" =~ ^cpu([0-9]+)$ ]] || break
            spec+="${spec:+,}${BASH_REMATCH[1]}"
        done < /proc/stat
    fi
    [[ "$spec" != "$CPU_ONLINE_SPEC" ]] || return 0
    CPU_ONLINE_SPEC=$spec
    CPU_IDS=()
    PREV_CPU_TOTAL=()
    PREV_CPU_IDLE=()
    IFS=, read -ra parts <<< "$spec"
    for part in "${parts[@]}"; do
        if [[ "$part" =~ ^([0-9]+)-([0-9]+)$ ]]; then
            for ((lo = 10#${BASH_REMATCH[1]}, hi = 10#${BASH_REMATCH[2]}; lo <= hi; lo++)); do
                CPU_IDS+=("$lo")
            done
        elif [[ "$part" =~ ^[0-9]+$ ]]; then
            CPU_IDS+=("$((10#$part))")
        fi
    done
    CPU_CORES=${#CPU_IDS[@]}
    if (( CPU_CORES == 0 )); then CPU_CORES=""; fi
}

discover_hardware() {
    HWMON_K10TEMP=$(find_hwmon k10temp) || HWMON_K10TEMP=""
    GPU_DRM=""
    GPU_IS_STRIX=0
    local card hw node n label
    for card in /sys/class/drm/card[0-9]*; do
        [[ "${card##*/}" =~ ^card[0-9]+$ && -d "$card/device" ]] || continue
        [[ "$(read_sysfs "$card/device/vendor")" == 0x1002 ]] || continue
        if [[ "$(read_sysfs "$card/device/device")" == 0x1586 ]]; then
            GPU_DRM="$card/device"
            GPU_IS_STRIX=1
            break
        fi
        [[ -n "$GPU_DRM" ]] || GPU_DRM="$card/device"
    done

    # Keep clocks, temperature and power on the same device even with two AMD GPUs.
    HWMON_AMDGPU=""
    GPU_TEMP_LABEL=edge
    GPU_POWER_LABEL=Power
    if [[ -n "$GPU_DRM" ]]; then
        for hw in "$GPU_DRM"/hwmon/hwmon*; do
            [[ "$(read_sysfs "$hw/name")" == amdgpu ]] || continue
            HWMON_AMDGPU=$hw
            GPU_TEMP_LABEL=$(read_sysfs "$hw/temp1_label" edge)
            GPU_POWER_LABEL=$(read_sysfs "$hw/power1_label" Power)
            break
        done
    fi

    cpu_ids_online
    CPU_TEMP_NODES=()
    CPU_TEMP_LABELS=()
    if [[ -n "$HWMON_K10TEMP" ]]; then
        for ((n = 1; n <= 18; n++)); do
            node="$HWMON_K10TEMP/temp${n}_input"
            [[ -r "$node" ]] || continue
            CPU_TEMP_NODES+=("$node")
            label="temp$n"
            (( n != 1 )) || label=Tctl   # k10temp ABI fixes temp1_input to the control temperature
            CPU_TEMP_LABELS+=("$(read_sysfs "${node%_input}_label" "$label")")
        done
    fi
}

# ── COLLECTORS ──
cpu_policy() {
    local attr=$1 id val first="" count=0 mixed=0
    for id in "${CPU_IDS[@]}"; do
        { IFS= read -r val < "/sys/devices/system/cpu/cpu$id/cpufreq/$attr"; } 2>/dev/null || continue
        [[ -n "$val" ]] || continue
        count=$((count + 1))
        if [[ -z "$first" ]]; then first=$val
        elif [[ "$first" != "$val" ]]; then mixed=1; fi
    done
    if (( mixed )); then first=mixed; fi
    if (( count == 0 )); then printf '?\n'
    elif (( count < CPU_CORES )); then printf '%s (partial)\n' "$first"
    else printf '%s\n' "$first"; fi
}

collect_cpu() {
    local i id freq_sum=0 freq_count=0
    if (( HARDWARE_TICK >= PROFILE_EVERY )); then
        discover_hardware
        HARDWARE_TICK=0
    else
        cpu_ids_online
    fi
    HARDWARE_TICK=$((HARDWARE_TICK + 1))

    CPU_FREQS=()
    CPU_FREQ_AVG=""
    for id in "${CPU_IDS[@]}"; do
        read_number "/sys/devices/system/cpu/cpu${id}/cpufreq/scaling_cur_freq" 1000
        [[ -n "$NUMBER" ]] || continue
        CPU_FREQS[id]=$NUMBER
        freq_sum=$((freq_sum + NUMBER))
        freq_count=$((freq_count + 1))
    done
    if (( freq_count )); then CPU_FREQ_AVG=$((freq_sum / freq_count)); fi
    CPU_GOVERNOR=$(cpu_policy scaling_governor)
    CPU_DRIVER=$(cpu_policy scaling_driver)
    CPU_EPP=$(cpu_policy energy_performance_preference)
    case "$(read_sysfs /sys/devices/system/cpu/cpufreq/boost)" in
        1) CPU_BOOST=on ;;
        0) CPU_BOOST=off ;;
        *) CPU_BOOST='?' ;;
    esac

    CPU_TEMP=""
    CPU_TEMPS=()
    for i in "${!CPU_TEMP_NODES[@]}"; do
        read_number "${CPU_TEMP_NODES[i]}" 1000 signed
        CPU_TEMPS+=("$NUMBER")
        if [[ "${CPU_TEMP_LABELS[i]}" == Tctl ]]; then CPU_TEMP=$NUMBER; fi
    done
    collect_cpu_load
}

collect_cpu_load() {
    local name user nice system idle iowait irq softirq steal id total d_total d_idle
    local counters='^([0-9]{1,17} ){7}[0-9]{1,17}$'
    CPU_LOAD=()
    if [[ ! -r /proc/stat ]]; then PREV_CPU_TOTAL=(); PREV_CPU_IDLE=(); return 0; fi
    while read -r name user nice system idle iowait irq softirq steal _; do
        [[ "$name" == cpu ]] && continue
        [[ "$name" =~ ^cpu([0-9]+)$ ]] || break
        id=$((10#${BASH_REMATCH[1]}))
        if [[ ! "$user $nice $system $idle $iowait $irq $softirq $steal" =~ $counters ]]; then
            unset 'PREV_CPU_TOTAL[id]' 'PREV_CPU_IDLE[id]'
            continue
        fi
        # Guest time is already counted in user and nice.
        total=$((10#$user + 10#$nice + 10#$system + 10#$idle + 10#$iowait + 10#$irq + 10#$softirq + 10#$steal))
        idle=$((10#$idle + 10#$iowait))
        if [[ -v "PREV_CPU_TOTAL[$id]" ]]; then
            d_total=$((total - PREV_CPU_TOTAL[id]))
            d_idle=$((idle - PREV_CPU_IDLE[id]))
            if (( d_total > 0 && d_idle >= 0 && d_idle <= d_total )); then
                CPU_LOAD[id]=$(( (d_total - d_idle) * 100 / d_total ))
            fi
        fi
        PREV_CPU_TOTAL[id]=$total
        PREV_CPU_IDLE[id]=$idle
    done < /proc/stat
    return 0
}

# A reset, a missing active row, or a table in a different format gives an unknown clock.
dpm_active() {
    local line pattern=':[[:space:]]*([0-9]{1,9})[[:space:]]*[mM][hH][zZ][[:space:]]+\*[[:space:]]*$'
    {
        while IFS= read -r line; do
            if [[ "$line" =~ $pattern ]]; then
                printf '%d\n' "$((10#${BASH_REMATCH[1]}))"
                return 0
            fi
        done < "$1"
    } 2>/dev/null || true
    return 0
}

collect_gpu() {
    GPU_DPM='?'
    GPU_SCLK=""; GPU_MCLK=""; GPU_BUSY=""; GPU_TEMP=""; GPU_POWER=""
    GPU_VRAM_USED=""; GPU_VRAM_TOTAL=""
    [[ -n "$GPU_DRM" ]] || return 0
    GPU_SCLK=$(dpm_active "$GPU_DRM/pp_dpm_sclk")
    GPU_MCLK=$(dpm_active "$GPU_DRM/pp_dpm_mclk")
    read_number "$GPU_DRM/gpu_busy_percent"
    if [[ -n "$NUMBER" ]] && (( NUMBER <= 100 )); then GPU_BUSY=$NUMBER; fi
    read_number "$GPU_DRM/mem_info_vram_used" 1048576; GPU_VRAM_USED=$NUMBER
    read_number "$GPU_DRM/mem_info_vram_total" 1048576; GPU_VRAM_TOTAL=$NUMBER
    GPU_DPM=$(read_sysfs "$GPU_DRM/power_dpm_force_performance_level" '?')
    [[ -n "$HWMON_AMDGPU" ]] || return 0
    if [[ -z "$GPU_SCLK" ]]; then read_number "$HWMON_AMDGPU/freq1_input" 1000000; GPU_SCLK=$NUMBER; fi
    if [[ -z "$GPU_MCLK" ]]; then read_number "$HWMON_AMDGPU/freq2_input" 1000000; GPU_MCLK=$NUMBER; fi
    read_number "$HWMON_AMDGPU/temp1_input" 1000 signed; GPU_TEMP=$NUMBER
    read_number "$HWMON_AMDGPU/power1_average" 1000000
    if [[ -z "$NUMBER" ]]; then read_number "$HWMON_AMDGPU/power1_input" 1000000; fi
    GPU_POWER=$NUMBER
}

# Lowest-metric usable IPv4 default route, else a carrier link, then any non-loopback link.
net_pick_iface() {
    local iface name dest flags metric mask best=-1
    NET_IFACE=""
    if [[ -r /proc/net/route ]]; then
        while read -r name dest _ flags _ _ metric mask _; do
            [[ "$dest" == 00000000 && "$mask" == 00000000 ]] || continue
            [[ "$flags" =~ ^[[:xdigit:]]+$ && "$metric" =~ ^[0-9]+$ && -e "/sys/class/net/$name" ]] || continue
            (( (16#$flags & 1) && !(16#$flags & 512) )) || continue   # UP, not REJECT
            metric=$((10#$metric))
            if (( best < 0 || metric < best )); then best=$metric; NET_IFACE=$name; fi
        done < /proc/net/route
        [[ -z "$NET_IFACE" ]] || return 0
    fi
    for iface in /sys/class/net/*; do
        [[ -d "$iface" ]] || continue
        name="${iface##*/}"
        [[ "$name" != lo ]] || continue
        [[ -n "$NET_IFACE" ]] || NET_IFACE=$name
        [[ ! -e "$iface/bridge" && ! -e "$iface/tun_flags" ]] || continue
        if [[ "$(read_sysfs "$iface/carrier")" == 1 ]]; then NET_IFACE=$name; break; fi
    done
    return 0
}

collect_network() {
    local prev_iface=$NET_IFACE now rx tx dt
    net_pick_iface
    NET_IP=""
    NET_RX_RATE=""; NET_TX_RATE=""
    collect_wifi
    if [[ "$NET_IFACE" != "$prev_iface" || -z "$NET_IFACE" ]]; then PREV_NET_TIME=0; fi
    [[ -n "$NET_IFACE" ]] || return 0

    NET_IP=$(timeout -k 1s 1s ip -4 -br addr show dev "$NET_IFACE" 2>/dev/null | awk 'NR==1{split($3,a,"/"); print a[1]}') || NET_IP=""
    read_number "/sys/class/net/$NET_IFACE/statistics/rx_bytes"; rx=$NUMBER
    read_number "/sys/class/net/$NET_IFACE/statistics/tx_bytes"; tx=$NUMBER
    if [[ -z "$rx" || -z "$tx" ]]; then PREV_NET_TIME=0; return 0; fi
    clock_ms
    now=$CLOCK_MS
    dt=$((now - PREV_NET_TIME))
    if (( PREV_NET_TIME > 0 && dt > 0 && rx >= PREV_NET_RX && tx >= PREV_NET_TX )); then
        NET_RX_RATE=$(( (rx - PREV_NET_RX) * 1000 / dt / 1024 ))
        NET_TX_RATE=$(( (tx - PREV_NET_TX) * 1000 / dt / 1024 ))
    fi
    PREV_NET_RX=$rx
    PREV_NET_TX=$tx
    PREV_NET_TIME=$now
}

collect_wifi() {
    NET_WIFI=0
    NET_WIFI_SIGNAL=""; NET_WIFI_SIGNAL_LABEL="Signal"
    NET_WIFI_BAND=""; NET_WIFI_CHANNEL=""; NET_POWERSAVE=""
    [[ -n "$NET_IFACE" ]] || return 0
    local iface="/sys/class/net/$NET_IFACE"
    [[ -d "$iface/phy80211" || -d "$iface/wireless" ]] || return 0
    NET_WIFI=1
    local line freq iw_out link_out associated=0 signal_label="Station signal"
    if command -v iw >/dev/null 2>&1 && link_out=$(LC_ALL=C timeout -k 1s 1s iw dev "$NET_IFACE" link 2>/dev/null); then
        while IFS= read -r line; do
            case $line in
                "Connected to "*) associated=1 ;;
                "MLD "*" stats:") signal_label="MLD signal" ;;
            esac
            if [[ "$line" =~ ^[[:space:]]*signal:[[:space:]]+(-?[0-9]+)[[:space:]]+dBm[[:space:]]*$ ]]; then
                NET_WIFI_SIGNAL=${BASH_REMATCH[1]}
                NET_WIFI_SIGNAL_LABEL=$signal_label
            fi
        done <<< "$link_out"
        # Authenticated-only, IBSS and disconnected output do not confirm a station association.
        if (( ! associated )); then NET_WIFI_SIGNAL=""; return 0; fi
        iw_out=$(LC_ALL=C timeout -k 1s 1s iw dev "$NET_IFACE" info 2>/dev/null) || iw_out=""
        while IFS= read -r line; do
            # iw prints an optional fractional MHz offset. Keep the primary frequency, not center1.
            if [[ "$line" =~ ^[[:space:]]*channel[[:space:]]+([0-9]+)[[:space:]]+\(([0-9]+)(\.[0-9]+)?[[:space:]]+MHz\) ]]; then
                NET_WIFI_CHANNEL=${BASH_REMATCH[1]}
                freq=$((10#${BASH_REMATCH[2]}))
                if (( freq >= 2400 && freq < 2500 )); then NET_WIFI_BAND=2.4
                elif (( freq >= 4900 && freq < 5925 )); then NET_WIFI_BAND=5
                elif (( freq >= 5925 && freq <= 7125 )); then NET_WIFI_BAND=6
                elif (( freq >= 57000 && freq <= 71000 )); then NET_WIFI_BAND=60; fi
                break
            fi
        done <<< "$iw_out"
        iw_out=$(LC_ALL=C timeout -k 1s 1s iw dev "$NET_IFACE" get power_save 2>/dev/null) || iw_out=""
        if [[ "$iw_out" =~ ^Power[[:space:]]save:[[:space:]](on|off)$ ]]; then NET_POWERSAVE=${BASH_REMATCH[1]}; fi
    fi
    if [[ -z "$NET_WIFI_SIGNAL" && -r /proc/net/wireless ]]; then
        local ifname level
        while read -r ifname _ _ level _; do
            if [[ "$ifname" == "${NET_IFACE}:" && "$level" =~ ^(-[0-9]+)\.?$ ]]; then
                NET_WIFI_SIGNAL=${BASH_REMATCH[1]}; break
            fi
        done < /proc/net/wireless
    fi
    return 0
}

# Compare the first root ext4 fstab entry with the installer rewrite and the live mount.
collect_root_options() {
    local live=$1 configured opt
    STOR_OPTS_OK=""; STOR_OPTS_TOTAL=""; STOR_OPTS_MISSING=""; STOR_FSTAB_MISSING=""; STOR_FSTAB_ISSUES=""
    [[ $STOR_FSTYPE == ext4 ]] || return 0
    configured=$(findmnt -snr -t ext4 -M / -o OPTIONS 2>/dev/null) || return 0
    configured=${configured%%$'\n'*}
    if [[ -z $configured || $configured =~ ^[0-9]+$ ]]; then
        STOR_FSTAB_ISSUES="missing or numeric-only options field"
        return 0
    fi

    for opt in defaults relatime atime strictatime nolazytime; do
        if [[ ",$configured," == *",$opt,"* ]]; then
            STOR_FSTAB_ISSUES+="${STOR_FSTAB_ISSUES:+$'\n'}remove $opt"
        fi
    done
    if [[ ",$configured," == *,commit=*,commit=*,* ]]; then
        STOR_FSTAB_ISSUES+="${STOR_FSTAB_ISSUES:+$'\n'}multiple commit= entries"
    fi

    STOR_OPTS_TOTAL=0
    for opt in "${EXPECT_FSTAB_OPTS[@]}"; do
        if [[ ",$configured," != *",$opt,"* ]]; then
            STOR_FSTAB_MISSING+="${STOR_FSTAB_MISSING:+ }$opt"
            continue
        fi
        STOR_OPTS_TOTAL=$((STOR_OPTS_TOTAL + 1))
        [[ -n $live ]] || continue
        if [[ ",$live," == *",$opt,"* ]]; then
            STOR_OPTS_OK=$((STOR_OPTS_OK + 1))
        else
            STOR_OPTS_OK=${STOR_OPTS_OK:-0}
            STOR_OPTS_MISSING+="${STOR_OPTS_MISSING:+ }$opt"
        fi
    done
    return 0
}

collect_storage() {
    local row total used pct opts devno path prev_disk=$STOR_DISK
    STOR_ROOT_TOTAL=""; STOR_ROOT_USED=""; STOR_ROOT_PCT=""
    row=$(LC_ALL=C df -B1 --output=size,used,pcent / 2>/dev/null) || row=""
    read -r total used pct <<< "${row##*$'\n'}"
    if [[ "$total" =~ ^[0-9]{1,18}$ && "$used" =~ ^[0-9]{1,18}$ && "$pct" =~ ^[0-9]+%$ ]]; then
        STOR_ROOT_TOTAL=$((10#$total / 1073741824))
        STOR_ROOT_USED=$((10#$used / 1073741824))
        STOR_ROOT_PCT=${pct%\%}
    fi

    row=$(findmnt -nr -T / -o FSTYPE,MAJ:MIN,OPTIONS 2>/dev/null) || row=""
    read -r STOR_FSTYPE devno opts <<< "$row"
    collect_root_options "$opts"
    STOR_FSTYPE=${STOR_FSTYPE:-?}

    # Match the mount's device number, including mapper aliases; follow a partition to its parent.
    STOR_DISK=""; STOR_SCHED='?'
    if [[ "$devno" =~ ^[0-9]+:[0-9]+$ && -e "/sys/dev/block/$devno" ]]; then
        path=$(readlink -f -- "/sys/dev/block/$devno") || path=""
        if [[ -f "$path/partition" ]]; then path=${path%/*}; fi
        if [[ -n "$path" && -d "/sys/block/${path##*/}" ]]; then STOR_DISK=${path##*/}; fi
    fi
    if [[ -n "$STOR_DISK" ]]; then
        local sched
        sched=$(read_sysfs "/sys/block/$STOR_DISK/queue/scheduler")
        if [[ "$sched" =~ \[([a-zA-Z0-9_-]+)\] ]]; then STOR_SCHED=${BASH_REMATCH[1]}
        elif [[ "$sched" =~ ^[a-zA-Z0-9_-]+$ ]]; then STOR_SCHED=$sched; fi
    fi
    if [[ "$prev_disk" != "$STOR_DISK" ]]; then PREV_IO_TIME=0; fi
    collect_storage_io
}

collect_storage_io() {
    local sectors_read sectors_written now dt
    STOR_IO_READ=""; STOR_IO_WRITE=""
    # Linux block stat fields 3 and 7 count 512-byte sectors, even on a 4Kn drive.
    if [[ -z "$STOR_DISK" ]] || ! { read -r _ _ sectors_read _ _ _ sectors_written _ < "/sys/block/$STOR_DISK/stat"; } 2>/dev/null \
        || [[ ! "$sectors_read" =~ ^[0-9]+$ || ! "$sectors_written" =~ ^[0-9]+$ ]]; then
        PREV_IO_TIME=0
        return 0
    fi
    clock_ms
    now=$CLOCK_MS
    dt=$((now - PREV_IO_TIME))
    if (( PREV_IO_TIME > 0 && dt > 0 && sectors_read >= PREV_IO_READ && sectors_written >= PREV_IO_WRITE )); then
        STOR_IO_READ=$(( (sectors_read - PREV_IO_READ) * 1000 / dt / 2048 ))
        STOR_IO_WRITE=$(( (sectors_written - PREV_IO_WRITE) * 1000 / dt / 2048 ))
    fi
    PREV_IO_READ=$sectors_read
    PREV_IO_WRITE=$sectors_written
    PREV_IO_TIME=$now
}

collect_systemd() {
    SYS_PRESENT=0
    SYS_FAILED_UNITS=""
    SYS_FAILED_COUNT=""
    SYS_TIMER_COUNT=""
    SYS_JOURNAL_ERRORS=""
    local failed timers boot
    # Even a host with systemctl installed can have no reachable system manager.
    if ! failed=$(system_probe systemctl list-units --state=failed --plain --no-legend --no-pager 2>/dev/null); then
        PROFILE_TICK=0
        return 0
    fi
    SYS_PRESENT=1
    SYS_FAILED_COUNT=$(awk 'NF {n++} END {print n+0}' <<< "$failed")
    SYS_FAILED_UNITS=$(awk 'NF {print $1}' <<< "$failed")
    if timers=$(system_probe systemctl list-units --type=timer --state=active --plain --no-legend --no-pager 2>/dev/null); then
        SYS_TIMER_COUNT=$(awk 'NF {n++} END {print n+0}' <<< "$timers")
    fi

    if (( PROFILE_TICK == 0 )); then
        collect_profile_units
        if [[ -z "$SYS_BOOT_TIME" ]] && boot=$(system_probe systemd-analyze --no-pager time 2>/dev/null); then
            boot=${boot%%$'\n'*}
            if [[ "$boot" == "Startup finished in "* ]]; then
                SYS_BOOT_TIME=${boot##*= }
                SYS_BOOT_TIME=${SYS_BOOT_TIME#Startup finished in }
                SYS_BOOT_TIME=${SYS_BOOT_TIME%.}
            fi
        fi
    fi
    PROFILE_TICK=$(( (PROFILE_TICK + 1) % PROFILE_EVERY ))
    if (( FOCUSED_PANEL == 5 && DETAIL_LEVEL == 1 )); then
        SYS_JOURNAL_ERRORS=$(system_probe journalctl --boot=0 --priority=err --since="5 minutes ago" \
            --lines=5 --no-pager --quiet --output=short-monotonic 2>/dev/null) || SYS_JOURNAL_ERRORS=""
    fi
    return 0
}

# Bound external manager, journal and firewall queries even when the bus is stalled.
system_probe() {
    LC_ALL=C SYSTEMD_COLORS=0 timeout --kill-after=0.25s 1s "$@" </dev/null
}

# 0 confirmed, 1 mismatch, 2 unverified, 3 inapplicable. The detail goes to the unit list.
profile_unit_verdict() {
    local kind=$1 unit=$2 load=$3 active=$4 file=$5
    if [[ -z "$load" || -z "$active" ]]; then
        printf 'unverified: unit data unavailable'; return 2
    fi
    if [[ "$kind" == mask ]]; then
        case "$active" in
            active|activating|reloading|refreshing)
                printf '%s, %s' "${file:-$load}" "$active"; return 1 ;;
        esac
        if [[ "$load" == not-found ]]; then printf 'n/a: absent'; return 3; fi
        if [[ -z "$file" ]]; then printf 'unverified: no unit-file state'; return 2; fi
        [[ "$file" == masked ]] && return 0
        printf '%s, %s' "$file" "$active"; return 1
    fi

    if [[ "$load" == not-found ]]; then
        if [[ "$unit" == nftables.service ]]; then printf 'not installed'; return 1; fi
        printf 'n/a: not installed'; return 3
    fi
    if [[ -z "$file" ]]; then printf 'unverified: no unit-file state'; return 2; fi
    if [[ "$file" != enabled || "$load" != loaded ]]; then
        printf '%s, %s, %s' "$load" "$file" "$active"; return 1
    fi
    if [[ "$unit" == nftables.service ]]; then
        case "$active" in
            active|reloading|refreshing|inactive) ;;
            *) printf '%s, %s' "$file" "$active"; return 1 ;;
        esac
        local chain rc=0
        if ! command -v nft >/dev/null 2>&1; then printf 'unverified: nft unavailable'; return 2; fi
        chain=$(system_probe nft list chain inet filter input 2>&1) || rc=$?
        if (( rc )); then
            if (( rc == 1 )) && [[ "$chain" == *"No such file or directory"* ]]; then
                printf 'input chain absent'; return 1
            fi
            printf 'unverified: cannot read input chain'; return 2
        fi
        # A successful empty or unrecognized reply gives no live policy evidence.
        if ! awk '/^[[:space:]]*chain input \{/ {seen=1} END {exit !seen}' <<< "$chain"; then
            printf 'unverified: no input chain data'; return 2
        fi
        # Match the base-chain declaration. A rule comment can contain the same words.
        if awk '/^[[:space:]]*type filter hook input[[:space:]][^;]*;[[:space:]]*policy drop;/ {found=1} END {exit !found}' <<< "$chain"; then
            return 0
        fi
        printf 'input chain lacks policy drop'; return 1
    fi
    case "$active" in active|reloading|refreshing) return 0 ;; esac
    if [[ "$unit" == bluetooth.service && "$active" == inactive && ! -d /sys/class/bluetooth ]]; then
        printf 'n/a: no Bluetooth controller'; return 3
    fi
    printf '%s, %s' "$file" "$active"; return 1
}

collect_profile_units() {
    local props unit load active file kind result reason list ok total unknown name
    local -a units
    local -A records=()
    # Some versions return nonzero for not-found units while still giving usable
    # properties. Match by Id or Names instead of assuming argument or field order.
    props=$(system_probe systemctl show --no-pager --all --property=Id,Names,LoadState,ActiveState,UnitFileState \
        -- "${EXPECT_SERVICES[@]}" "${EXPECT_MASK[@]}" 2>/dev/null) || :
    while IFS='|' read -r name load active file; do
        [[ "$name" =~ ^[a-zA-Z0-9_.@-]+$ ]] || continue
        records["$name"]="$load|$active|$file"
    done < <(awk 'BEGIN {RS=""; FS="\n"} {
        id=names=load=active=file=""
        for (i=1; i<=NF; i++) {
            if ($i ~ /^Id=/) id=substr($i,4)
            else if ($i ~ /^Names=/) names=substr($i,7)
            else if ($i ~ /^LoadState=/) load=substr($i,11)
            else if ($i ~ /^ActiveState=/) active=substr($i,13)
            else if ($i ~ /^UnitFileState=/) file=substr($i,15)
        }
        n=split(id " " names,a," ")
        for (i=1; i<=n; i++) print a[i] "|" load "|" active "|" file
    }' <<< "$props")

    for kind in service mask; do
        if [[ "$kind" == service ]]; then units=("${EXPECT_SERVICES[@]}"); else units=("${EXPECT_MASK[@]}"); fi
        ok=0; total=${#units[@]}; unknown=0; list=""
        for unit in "${units[@]}"; do
            IFS='|' read -r load active file <<< "${records[$unit]-}"
            result=0
            reason=$(profile_unit_verdict "$kind" "$unit" "$load" "$active" "$file") || result=$?
            case "$result" in
                0) ok=$((ok + 1)); continue ;;
                2) unknown=$((unknown + 1)) ;;
                3) total=$((total - 1)) ;;
            esac
            list+="${list:+$'\n'}$unit ($reason)"
        done
        if [[ "$kind" == service ]]; then
            SYS_SVC_OK=$ok; SYS_SVC_TOTAL=$total; SYS_SVC_UNKNOWN=$unknown; SYS_SVC_BAD=$list
        else
            SYS_MASK_OK=$ok; SYS_MASK_TOTAL=$total; SYS_MASK_UNKNOWN=$unknown; SYS_MASK_BAD=$list
        fi
    done
    return 0
}

# collect_cpu and collect_gpu read the temperatures and socket draw; here only nodes an APU may lack
collect_thermal() {
    THERM_FAN=""; THERM_TDP=""
    [[ -n "$HWMON_AMDGPU" ]] || return 0
    read_number "$HWMON_AMDGPU/fan1_input"; THERM_FAN=$NUMBER
    read_number "$HWMON_AMDGPU/power1_cap" 1000000; THERM_TDP=$NUMBER
}

collect_all() {
    collect_cpu
    collect_gpu
    collect_network
    collect_storage
    collect_systemd
    collect_thermal
    return 0
}

# ── RENDERING HELPERS ──
# Untrusted diagnostic and device text must occupy one line with a predictable cell width.
# Bash's C-locale quoting preserves non-ASCII and control bytes as readable escapes.
terminal_literal() {
    local LC_ALL=C
    if [[ $1 == *[![:print:]]* ]]; then
        printf -v TERM_LITERAL '%q' "$1"
    else
        TERM_LITERAL=$1
    fi
}

# Clip trusted single-cell text. Only SGR attributes generated by this script occur here.
clip_visible() {
    local text=$1 available=$2 sgr chunk
    CLIPPED=""
    while [[ -n $text ]] && (( available > 0 )); do
        if [[ $text == $'\e['+([0-9\;])m* ]]; then
            sgr=${text%%m*}m
            CLIPPED+=$sgr
            text=${text#*m}
        elif [[ $text == $'\e'* ]]; then
            CLIPPED+='?'
            text=${text:1}
            available=$((available - 1))
        else
            chunk=${text%%$'\e'*}
            CLIPPED+=${chunk:0:available}
            available=$((available - ${#chunk}))
            text=${text#"$chunk"}
        fi
    done
}

# Compose the complete frame before writing it, keeping scrolling and clipping local to panels.
put() {
    local row=$1 col=$2 color=$3 text=$4 plain available
    if (( FOCUSED_PANEL > 0 && row > 3 )); then
        (( row > last_row )) && last_row=$row
        row=$((row - PANEL_SCROLL))
        (( row > 3 )) || return 0
    fi
    (( row >= 1 && row <= ROWS - 2 && col >= 1 && col <= PUT_EDGE )) || return 0
    available=$((PUT_EDGE - col + 1))
    plain=${text//$'\e['*([0-9;])m/}
    if (( ${#plain} > available )); then
        clip_visible "$text" "$available"
        text=$CLIPPED
    fi
    frame+=$'\e['${row}';'${col}'H'${color}${text}${C_RESET}
}

# Status segments form a prefix in priority order.
sb_add() {
    local plain=${1//$'\e['*([0-9;])m/}
    if (( SB_USED + ${#plain} > COLS )); then
        SB_USED=$COLS
    else
        SB_OUT+=$1
        SB_USED=$((SB_USED + ${#plain}))
    fi
}

# Empty numeric samples always stay distinct from a measured zero.
color_threshold() {
    local value=$1 warn=$2 crit=$3
    if [[ -z $value ]]; then printf '%s' "$C_DIM"
    elif (( value >= crit )); then printf '%s' "$C_RED"
    elif (( value >= warn )); then printf '%s' "$C_YELLOW"
    else printf '%s' "$C_GREEN"; fi
}

reading() {
    local value=$1 unit=$2 color=${3:-}
    if [[ -z $value ]]; then printf '%s?%s' "$C_DIM" "$C_RESET"
    else printf '%s%s%s%s' "$color" "$value" "$unit" "$C_RESET"; fi
}

expected() {
    local value=$1 target=$2 color=$C_YELLOW
    case $value in
        ''|'?'|unknown|"$target (partial)") color=$C_DIM ;;
        "$target") color=$C_GREEN ;;
    esac
    printf '%s%s%s' "$color" "${value:-?}" "$C_RESET"
}

tally() {
    local met=$1 total=$2 unknown=${3:-0} color
    if [[ -z $total ]]; then printf '%s?%s' "$C_DIM" "$C_RESET"; return; fi
    if (( total == 0 )); then printf '%sn/a%s' "$C_DIM" "$C_RESET"; return; fi
    if [[ -z $met ]]; then printf '%s?%s' "$C_DIM" "$C_RESET"; return; fi
    if (( met == total )); then color=$C_GREEN
    elif (( met + unknown == total )); then color=$C_YELLOW
    else color=$C_RED; fi
    printf '%s%d/%d%s' "$color" "$met" "$total" "$C_RESET"
}

fmt_rate() {
    local kb=$1
    if [[ -z $kb ]]; then printf '?'
    elif (( kb >= 1024 )); then printf '%d.%d MiB/s' "$((kb / 1024))" "$((kb % 1024 * 10 / 1024))"
    else printf '%d KiB/s' "$kb"; fi
}

cpu_load_avg() {
    local sum=0 count=0 id value
    for id in "${CPU_IDS[@]}"; do
        value=${CPU_LOAD[id]:-}
        [[ -n $value ]] || continue
        sum=$((sum + value))
        count=$((count + 1))
    done
    if (( count > 0 )); then printf '%d' "$((sum / count))"; fi
    return 0
}

utilization() {
    reading "$1" '%' "$(color_threshold "$1" 60 90)"
}

wifi_signal() {
    local magnitude=${NET_WIFI_SIGNAL#-} color=$C_DIM
    if [[ $magnitude =~ ^[0-9]{1,3}$ ]]; then
        color=$(color_threshold "$((10#$magnitude))" 60 75)
    fi
    reading "$NET_WIFI_SIGNAL" ' dBm' "$color"
}

cpu_temperature() {
    reading "$1" "$degrees" "$(color_threshold "$1" "$((BIOS_TJMAX - 20))" "$BIOS_TJMAX")"
}

# Only the target APU's PPT channel can be compared with its profile socket-power reference.
socket_power() {
    if [[ $GPU_IS_STRIX == 1 && $GPU_POWER_LABEL == PPT ]]; then
        reading "$GPU_POWER" W "$(color_threshold "$GPU_POWER" "$((BIOS_PPT_CEILING * 9 / 10))" "$((BIOS_PPT_CEILING + 5))")"
        printf '/%dW' "$BIOS_PPT_CEILING"
    else
        reading "$GPU_POWER" W
    fi
}

mount_tally() {
    if [[ -n $STOR_FSTYPE && $STOR_FSTYPE != '?' && $STOR_FSTYPE != ext4 ]]; then
        printf 'n/a'
    else
        tally "$STOR_OPTS_OK" "$STOR_OPTS_TOTAL"
    fi
}

scheduler_value() {
    if [[ $STOR_DISK == nvme* ]]; then expected "$STOR_SCHED" "$EXPECT_IO_SCHED"
    else printf '%s' "${STOR_SCHED:-?}"; fi
}

render_panel_header() {
    local row=$1 col=$2 width=$3 title=$4 pad
    local remaining=$((width - ${#title} - 1))
    if (( remaining > 0 )); then
        printf -v pad '%*s' "$remaining" ''
        title+=" ${C_RESET}${C_DIM}${pad// /$rule}"
    fi
    put "$row" "$col" "${C_BOLD}${C_CYAN}" "$title"
}

render_cpu_panel() {
    local r=$1 c=$2 w=$3 h=$4 id cores=""
    render_panel_header "$r" "$c" "$w" CPU
    put $((r+1)) "$c" "$C_WHITE" "Avg: $(reading "$CPU_FREQ_AVG" ' MHz')  Load: $(utilization "$load_avg")"
    put $((r+2)) "$c" "$C_WHITE" "Temp: $(cpu_temperature "$CPU_TEMP")  Gov: $(expected "$CPU_GOVERNOR" "$EXPECT_GOVERNOR")"
    put $((r+3)) "$c" "$C_WHITE" "EPP: $(expected "$CPU_EPP" "$EXPECT_EPP")  CPUs: ${CPU_CORES:-?}"
    if (( h > 4 )); then
        for id in "${CPU_IDS[@]:0:8}"; do cores+="cpu$id:${CPU_FREQS[id]:-?} "; done
        put $((r+4)) "$c" "$C_DIM" "$cores"
    fi
}

render_gpu_panel() {
    local r=$1 c=$2 w=$3 vram='?'
    render_panel_header "$r" "$c" "$w" GPU
    if [[ -z $GPU_DRM ]]; then put $((r+1)) "$c" "$C_DIM" 'No AMD GPU detected'; return; fi
    if [[ -n $GPU_VRAM_USED && -n $GPU_VRAM_TOTAL ]]; then
        printf -v vram '%d.%d/%d.%d GiB' "$((GPU_VRAM_USED/1024))" "$((GPU_VRAM_USED%1024*10/1024))" "$((GPU_VRAM_TOTAL/1024))" "$((GPU_VRAM_TOTAL%1024*10/1024))"
    fi
    put $((r+1)) "$c" "$C_WHITE" "SCLK: $(reading "$GPU_SCLK" ' MHz')  Busy: $(utilization "$GPU_BUSY")"
    put $((r+2)) "$c" "$C_WHITE" "Temp: $(reading "$GPU_TEMP" "$degrees")  VRAM: $vram"
    put $((r+3)) "$c" "$C_WHITE" "$GPU_POWER_LABEL: $(reading "$GPU_POWER" W)  DPM: $(expected "$GPU_DPM" "$EXPECT_GPU_DPM")"
}

render_network_panel() {
    local r=$1 c=$2 w=$3
    render_panel_header "$r" "$c" "$w" NETWORK
    put $((r+1)) "$c" "$C_WHITE" "IF: ${NET_IFACE:-none}  IP: ${NET_IP:-?}"
    put $((r+2)) "$c" "$C_WHITE" "RX $(fmt_rate "$NET_RX_RATE")  TX $(fmt_rate "$NET_TX_RATE")"
    if (( NET_WIFI )); then
        put $((r+3)) "$c" "$C_WHITE" "$NET_WIFI_SIGNAL_LABEL: $(wifi_signal)  $(reading "$NET_WIFI_BAND" ' GHz')  Ch: ${NET_WIFI_CHANNEL:-?}"
    elif [[ -n $NET_IFACE ]]; then
        put $((r+3)) "$c" "$C_DIM" 'Non-Wi-Fi interface'
    else
        put $((r+3)) "$c" "$C_DIM" 'No network interface'
    fi
}

render_storage_panel() {
    local r=$1 c=$2 w=$3 h=$4
    render_panel_header "$r" "$c" "$w" STORAGE
    put $((r+1)) "$c" "$C_WHITE" "/: $(reading "$STOR_ROOT_PCT" '%' "$(color_threshold "$STOR_ROOT_PCT" 75 90)")  ${STOR_ROOT_USED:-?}/${STOR_ROOT_TOTAL:-?} GiB  ${STOR_FSTYPE:-?}"
    put $((r+2)) "$c" "$C_WHITE" "Live opts: $(mount_tally)  Sched: $(scheduler_value)"
    put $((r+3)) "$c" "$C_WHITE" "I/O R: $(reading "$STOR_IO_READ" ' MiB/s')  W: $(reading "$STOR_IO_WRITE" ' MiB/s')"
    if (( h > 4 )); then
        if [[ -n $STOR_FSTAB_ISSUES ]]; then put $((r+4)) "$c" "$C_YELLOW" "fstab: ${STOR_FSTAB_ISSUES%%$'\n'*}"
        elif [[ -n $STOR_FSTAB_MISSING ]]; then put $((r+4)) "$c" "$C_YELLOW" "fstab missing: $STOR_FSTAB_MISSING"
        elif [[ -n $STOR_OPTS_MISSING ]]; then put $((r+4)) "$c" "$C_YELLOW" "Live missing: $STOR_OPTS_MISSING"; fi
    fi
}

failed_count() {
    local color=$C_GREEN
    [[ -n $SYS_FAILED_COUNT ]] && (( SYS_FAILED_COUNT > 0 )) && color=$C_RED
    reading "$SYS_FAILED_COUNT" '' "$color"
}

render_systemd_panel() {
    local r=$1 c=$2 w=$3 h=$4
    render_panel_header "$r" "$c" "$w" SYSTEMD
    if (( ! SYS_PRESENT )); then put $((r+1)) "$c" "$C_DIM" 'Systemd manager unavailable'; return; fi
    put $((r+1)) "$c" "$C_WHITE" "Failed: $(failed_count)  Boot: ${SYS_BOOT_TIME:-?}"
    put $((r+2)) "$c" "$C_WHITE" "Services: $(tally "$SYS_SVC_OK" "$SYS_SVC_TOTAL" "$SYS_SVC_UNKNOWN")  Masks: $(tally "$SYS_MASK_OK" "$SYS_MASK_TOTAL" "$SYS_MASK_UNKNOWN")"
    put $((r+3)) "$c" "$C_WHITE" "Timers: ${SYS_TIMER_COUNT:-?}  Unverified: $((SYS_SVC_UNKNOWN + SYS_MASK_UNKNOWN))"
    if [[ -n $SYS_FAILED_UNITS ]] && (( h > 4 )); then
        terminal_literal "${SYS_FAILED_UNITS%%$'\n'*}"
        put $((r+4)) "$c" "$C_RED" "Failed: $TERM_LITERAL"
    fi
}

render_thermal_panel() {
    local r=$1 c=$2 w=$3 h=$4
    render_panel_header "$r" "$c" "$w" THERMAL
    put $((r+1)) "$c" "$C_WHITE" "Tctl: $(cpu_temperature "$CPU_TEMP")  GPU: $(reading "$GPU_TEMP" "$degrees")"
    local power extra='' i
    power="$GPU_POWER_LABEL: $(socket_power)"
    if [[ -n $THERM_TDP ]]; then power+="  Cap: ${THERM_TDP}W"; fi
    put $((r+2)) "$c" "$C_WHITE" "$power"
    for i in "${!CPU_TEMPS[@]}"; do
        [[ ${CPU_TEMP_LABELS[i]} == Tctl ]] && continue
        terminal_literal "${CPU_TEMP_LABELS[i]}"
        extra+="${extra:+  }$TERM_LITERAL: $(reading "${CPU_TEMPS[i]}" "$degrees")"
    done
    if [[ -n $extra ]]; then put $((r+3)) "$c" "$C_WHITE" "$extra"
    else put $((r+3)) "$c" "$C_DIM" "Profile TjMax: ${BIOS_TJMAX}${degrees}"; fi
    if [[ -n $THERM_FAN ]] && (( h > 4 )); then put $((r+4)) "$c" "$C_WHITE" "Fan: $THERM_FAN RPM"; fi
}

# ── EXPANDED PANELS ──
# Expanded panels emit logical rows. put maps their scrollable body into the viewport.
detail_row() {
    put "$row" 2 "$1" "$2"
    row=$((row + 1))
}

detail_literal() {
    terminal_literal "${1:0:COLS}"
    detail_row "$2" "  $TERM_LITERAL"
}

render_cpu_expanded() {
    local id i
    detail_row "$C_WHITE" "Average: $(reading "$CPU_FREQ_AVG" ' MHz')  Load: $(utilization "$load_avg")  CPUs: ${CPU_CORES:-?}"
    detail_row "$C_WHITE" "Boost:    $(expected "$CPU_BOOST" "$EXPECT_CPU_BOOST") (expected $EXPECT_CPU_BOOST)"
    detail_row "$C_WHITE" "Driver:   $(expected "$CPU_DRIVER" "$EXPECT_SCALING_DRIVER") (expected $EXPECT_SCALING_DRIVER)"
    detail_row "$C_WHITE" "Governor: $(expected "$CPU_GOVERNOR" "$EXPECT_GOVERNOR") (expected $EXPECT_GOVERNOR)"
    detail_row "$C_WHITE" "EPP:      $(expected "$CPU_EPP" "$EXPECT_EPP") (expected $EXPECT_EPP)"
    detail_row "$C_WHITE" "Tctl:     $(cpu_temperature "$CPU_TEMP") (profile TjMax ${BIOS_TJMAX}${degrees})"
    for i in "${!CPU_TEMPS[@]}"; do
        [[ ${CPU_TEMP_LABELS[i]} == Tctl ]] && continue
        terminal_literal "${CPU_TEMP_LABELS[i]}"
        detail_row "$C_WHITE" "$TERM_LITERAL: $(reading "${CPU_TEMPS[i]}" "$degrees")"
    done
    if (( DETAIL_LEVEL )); then
        detail_row "$C_BOLD" 'Logical CPU    MHz    Load'
        local line
        for id in "${CPU_IDS[@]}"; do
            # Skip formatting off-screen cores but retain their rows for navigation.
            if (( row > 3 + PANEL_SCROLL && row - PANEL_SCROLL <= ROWS - 2 )); then
                printf -v line 'cpu%-7s %7s    %s' "$id" "${CPU_FREQS[id]:-?}" "$(utilization "${CPU_LOAD[id]:-}")"
                put "$row" 2 "$C_WHITE" "$line"
            fi
            last_row=$row
            row=$((row+1))
        done
    else
        detail_row "$C_DIM" 'Press d for per-CPU samples.'
    fi
}

render_gpu_expanded() {
    if [[ -z $GPU_DRM ]]; then detail_row "$C_DIM" 'No AMD GPU detected'; return; fi
    detail_row "$C_WHITE" "Shader clock: $(reading "$GPU_SCLK" ' MHz')"
    detail_row "$C_WHITE" "Memory clock: $(reading "$GPU_MCLK" ' MHz')"
    detail_row "$C_WHITE" "GPU busy:     $(utilization "$GPU_BUSY")"
    detail_row "$C_WHITE" "GPU $GPU_TEMP_LABEL: $(reading "$GPU_TEMP" "$degrees")"
    local vram_pct='' f line
    if [[ -n $GPU_VRAM_USED && -n $GPU_VRAM_TOTAL ]] && (( GPU_VRAM_TOTAL > 0 )); then
        vram_pct=" ($((GPU_VRAM_USED * 100 / GPU_VRAM_TOTAL))%)"
    fi
    detail_row "$C_WHITE" "VRAM: ${GPU_VRAM_USED:-?} / ${GPU_VRAM_TOTAL:-?} MiB$vram_pct"
    detail_row "$C_WHITE" "$GPU_POWER_LABEL draw: $(reading "$GPU_POWER" ' W')"
    detail_row "$C_WHITE" "DPM level: $(expected "$GPU_DPM" "$EXPECT_GPU_DPM") (expected $EXPECT_GPU_DPM)"
    if (( DETAIL_LEVEL )); then
        for f in pp_dpm_sclk pp_dpm_mclk; do
            [[ -r "$GPU_DRM/$f" ]] || continue
            detail_row "$C_BOLD" "$f"
            { while IFS= read -r line; do detail_literal "$line" "$C_WHITE"; done < "$GPU_DRM/$f"; } 2>/dev/null || true
        done
    fi
}

render_network_expanded() {
    detail_row "$C_WHITE" "Interface:  ${NET_IFACE:-none}"
    detail_row "$C_WHITE" "IPv4:       ${NET_IP:-?}"
    detail_row "$C_WHITE" "RX rate:    $(fmt_rate "$NET_RX_RATE")"
    detail_row "$C_WHITE" "TX rate:    $(fmt_rate "$NET_TX_RATE")"
    if (( NET_WIFI )); then
        detail_row "$C_BOLD" 'Wi-Fi'
        detail_row "$C_WHITE" "$NET_WIFI_SIGNAL_LABEL: $(wifi_signal)"
        detail_row "$C_WHITE" "Band:       $(reading "$NET_WIFI_BAND" ' GHz')"
        detail_row "$C_WHITE" "First reported channel: ${NET_WIFI_CHANNEL:-?}"
        detail_row "$C_WHITE" "Power save: $(expected "$NET_POWERSAVE" "$EXPECT_WIFI_PS_STATE") (NetworkManager $EXPECT_WIFI_POWERSAVE = $EXPECT_WIFI_PS_STATE)"
    fi
    if (( DETAIL_LEVEL )); then
        detail_row "$C_BOLD" 'Interface            RX bytes        TX bytes  State'
        local iface name line rx tx state
        for iface in /sys/class/net/*; do
            [[ -d $iface && ${iface##*/} != lo ]] || continue
            terminal_literal "${iface##*/}"; name=$TERM_LITERAL
            rx=$(read_sysfs "$iface/statistics/rx_bytes" '?')
            tx=$(read_sysfs "$iface/statistics/tx_bytes" '?')
            state=$(read_sysfs "$iface/operstate" '?')
            printf -v line '%-15s %14s %15s  %s' "$name" "$rx" "$tx" "$state"
            detail_literal "$line" "$C_WHITE"
        done
    fi
}

render_storage_expanded() {
    detail_row "$C_WHITE" "Root:       ${STOR_ROOT_USED:-?}/${STOR_ROOT_TOTAL:-?} GiB ($(reading "$STOR_ROOT_PCT" '%' "$(color_threshold "$STOR_ROOT_PCT" 75 90)"))"
    detail_row "$C_WHITE" "Filesystem: ${STOR_FSTYPE:-?}"
    detail_row "$C_WHITE" "Device:     ${STOR_DISK:-?}"
    local expected_sched='' line
    [[ $STOR_DISK == nvme* ]] && expected_sched=" (expected $EXPECT_IO_SCHED)"
    detail_row "$C_WHITE" "Scheduler:  $(scheduler_value)$expected_sched"
    detail_row "$C_WHITE" "Configured ext4 options active: $(mount_tally)"
    if [[ -n $STOR_FSTAB_ISSUES ]]; then
        while IFS= read -r line; do detail_row "$C_YELLOW" "fstab: $line"; done <<< "$STOR_FSTAB_ISSUES"
    fi
    if [[ -n $STOR_FSTAB_MISSING ]]; then detail_row "$C_YELLOW" "Missing from fstab: $STOR_FSTAB_MISSING"; fi
    if [[ -n $STOR_OPTS_MISSING ]]; then detail_row "$C_YELLOW" "Configured but absent live: $STOR_OPTS_MISSING"; fi
    detail_row "$C_WHITE" "Disk reads:  $(reading "$STOR_IO_READ" ' MiB/s')"
    detail_row "$C_WHITE" "Disk writes: $(reading "$STOR_IO_WRITE" ' MiB/s')"
    if (( DETAIL_LEVEL )); then
        detail_row "$C_BOLD" 'Mounted ext4 / vfat filesystems'
        while IFS= read -r line; do detail_literal "$line" "$C_WHITE"; done < <(findmnt -rno TARGET,FSTYPE,OPTIONS -t ext4,vfat 2>/dev/null)
    fi
}

render_unit_list() {
    local unit color
    while IFS= read -r unit; do
        [[ -n $unit ]] || continue
        color=$2
        if [[ $2 == "$C_RED" && $unit == *' (n/a:'* ]]; then color=$C_DIM; fi
        if [[ $2 == "$C_RED" && $unit == *' (unverified:'* ]]; then color=$C_YELLOW; fi
        detail_literal "$unit" "$color"
    done <<< "$1"
}

render_systemd_expanded() {
    if (( ! SYS_PRESENT )); then detail_row "$C_DIM" 'Systemd manager unavailable'; return; fi
    detail_row "$C_WHITE" "Failed units:  $(failed_count)"
    detail_row "$C_WHITE" "Boot time:     ${SYS_BOOT_TIME:-?}"
    detail_row "$C_WHITE" "Active timers: ${SYS_TIMER_COUNT:-?}"
    detail_row "$C_BOLD" "Profile units (ry-install $PROFILE_VERSION)"
    detail_row "$C_WHITE" "Services confirmed: $(tally "$SYS_SVC_OK" "$SYS_SVC_TOTAL" "$SYS_SVC_UNKNOWN")   Unverified: $SYS_SVC_UNKNOWN"
    render_unit_list "$SYS_SVC_BAD" "$C_RED"
    detail_row "$C_WHITE" "Masks confirmed:    $(tally "$SYS_MASK_OK" "$SYS_MASK_TOTAL" "$SYS_MASK_UNKNOWN")   Unverified: $SYS_MASK_UNKNOWN"
    render_unit_list "$SYS_MASK_BAD" "$C_RED"
    if [[ -n $SYS_FAILED_UNITS ]]; then
        detail_row "$C_RED" 'Failed units'
        render_unit_list "$SYS_FAILED_UNITS" "$C_RED"
    fi
    if (( DETAIL_LEVEL )) && [[ -n $SYS_JOURNAL_ERRORS ]]; then
        detail_row "$C_YELLOW" 'Visible journal errors (current boot, last 5 minutes)'
        render_unit_list "$SYS_JOURNAL_ERRORS" "$C_WHITE"
    fi
}

render_thermal_expanded() {
    local i node label value
    detail_row "$C_BOLD" Temperatures
    if (( ${#CPU_TEMPS[@]} == 0 )); then detail_row "$C_DIM" 'k10temp: unavailable'; fi
    for i in "${!CPU_TEMPS[@]}"; do
        terminal_literal "${CPU_TEMP_LABELS[i]}"
        if [[ $TERM_LITERAL == Tctl ]]; then value=$(cpu_temperature "${CPU_TEMPS[i]}")
        else value=$(reading "${CPU_TEMPS[i]}" "$degrees"); fi
        detail_row "$C_WHITE" "$TERM_LITERAL (k10temp): $value"
    done
    detail_row "$C_WHITE" "GPU $GPU_TEMP_LABEL: $(reading "$GPU_TEMP" "$degrees")"
    detail_row "$C_DIM" "Profile TjMax: ${BIOS_TJMAX}${degrees}"
    detail_row "$C_BOLD" Power
    detail_row "$C_WHITE" "$GPU_POWER_LABEL draw: $(socket_power)"
    detail_row "$C_WHITE" "Reported cap: $(reading "$THERM_TDP" ' W')"
    detail_row "$C_DIM" "GTR9 profile: ${BIOS_PPT_CEILING} W flat SPL/fPPT/sPPT"
    detail_row "$C_BOLD" Cooling
    detail_row "$C_WHITE" "Fan: $(reading "$THERM_FAN" ' RPM')"
    if (( DETAIL_LEVEL )) && [[ -n $HWMON_AMDGPU ]]; then
        for node in "$HWMON_AMDGPU"/in[0-9]*_input; do
            [[ -r $node ]] || continue
            label=$(read_sysfs "${node%_input}_label" "${node##*/}")
            value=$(read_sysfs "$node" '?')
            detail_literal "$label: $value mV" "$C_WHITE"
        done
    fi
}

# ── CHROME ──
render_header() {
    local i label strip='' used=0 clock title=" ry-dashboard v$VERSION " rec='' rec_w=0 gap
    local names=(OVR CPU GPU NET DISK SYS THERM)
    for i in "${!names[@]}"; do
        label=" ${names[i]} "
        if (( i == FOCUSED_PANEL )); then label="[${names[i]}]"; fi
        strip+=$label
    done
    if (( LOG_ENABLED )); then rec=" ${C_RED}REC${C_RESET}"; rec_w=4; fi
    local avail=$((COLS - rec_w))
    clock=$(date +%H:%M:%S) || clock=''
    if (( ${#title} + ${#strip} > avail )); then title=''; fi
    used=$((${#title} + ${#strip}))
    if (( used + ${#clock} + 2 > avail )); then clock=''; else clock=" $clock "; fi
    printf -v gap '%*s' "$((avail - used - ${#clock}))" ''
    frame+=$'\e[1;1H'${C_BG_BLUE}${C_WHITE}${C_BOLD}${title}${strip}${gap}${clock}${C_RESET}${rec}
}

render_footer() {
    local text color=$C_DIM
    if [[ -n $FOOTER_NOTE ]]; then
        terminal_literal "$FOOTER_NOTE"
        text=" $TERM_LITERAL"; color=$C_YELLOW
    elif (( FOCUSED_PANEL > 0 )); then
        text=' q quit  0 grid  d detail'
        (( PANEL_SCROLL_MAX > 0 )) && text+="  j/k scroll $PANEL_SCROLL/$PANEL_SCROLL_MAX"
        text+="  l log  r refresh  +/- ${INTERVAL}s"
    else
        text=" q quit  1-6 panels  l log  r refresh  +/- ${INTERVAL}s"
    fi
    frame+=$'\e['${ROWS}';1H'${color}${text:0:COLS}${C_RESET}
}

render_statusbar() {
    local system='?' profile='?' total met unknown
    if (( SYS_PRESENT )); then
        system=$(failed_count)
        total=$((SYS_SVC_TOTAL + SYS_MASK_TOTAL))
        met=$((SYS_SVC_OK + SYS_MASK_OK))
        unknown=$((SYS_SVC_UNKNOWN + SYS_MASK_UNKNOWN))
        profile=$(tally "$met" "$total" "$unknown")
        (( unknown > 0 )) && profile+=" (${unknown}?)"
    fi
    SB_OUT=''; SB_USED=0
    sb_add " SYS:$system  PRF:$profile"
    sb_add "  CPU:$(reading "$CPU_FREQ_AVG" MHz) $(cpu_temperature "$CPU_TEMP") $(utilization "$load_avg")"
    sb_add "  GPU:$(reading "$GPU_SCLK" MHz) $(reading "$GPU_TEMP" "$degrees") $(utilization "$GPU_BUSY")"
    sb_add "  RX:$(fmt_rate "$NET_RX_RATE") TX:$(fmt_rate "$NET_TX_RATE")"
    frame+=$'\e['$((ROWS-1))';1H'${C_BOLD}${SB_OUT}${C_RESET}
}

render_overview() {
    local start=3 panel_h=$(( (ROWS - 4) / 3 )) width=$(( (COLS - 3) / 2 )) right
    right=$((width + 3))
    PUT_EDGE=$((width + 1))
    render_cpu_panel     "$start"             2 "$width" "$panel_h"
    render_thermal_panel $((start+panel_h))   2 "$width" "$panel_h"
    render_storage_panel $((start+2*panel_h)) 2 "$width" "$panel_h"
    PUT_EDGE=$COLS
    render_gpu_panel     "$start"             "$right" "$width" "$panel_h"
    render_network_panel $((start+panel_h))   "$right" "$width" "$panel_h"
    render_systemd_panel $((start+2*panel_h)) "$right" "$width" "$panel_h"
}

render_expanded() {
    local titles=('' CPU GPU NETWORK STORAGE SYSTEMD THERMAL)
    local body=(unused render_cpu_expanded render_gpu_expanded render_network_expanded render_storage_expanded render_systemd_expanded render_thermal_expanded)
    local row=4 last_row=3 prefix=$frame
    PUT_EDGE=$COLS
    render_panel_header 3 2 "$((COLS-2))" "${titles[FOCUSED_PANEL]} - Detailed"
    "${body[FOCUSED_PANEL]}"
    PANEL_SCROLL_MAX=$((last_row - (ROWS - 2)))
    (( PANEL_SCROLL_MAX >= 0 )) || PANEL_SCROLL_MAX=0
    if (( PANEL_SCROLL > PANEL_SCROLL_MAX )); then
        # A resize or a shorter live list can move the viewport beyond the last row.
        PANEL_SCROLL=$PANEL_SCROLL_MAX
        row=4; last_row=3; frame=$prefix
        render_panel_header 3 2 "$((COLS-2))" "${titles[FOCUSED_PANEL]} - Detailed"
        "${body[FOCUSED_PANEL]}"
    fi
}

render() {
    local frame=$'\e[2J\e[H' degrees='°C' rule=─ load_avg field
    # In a single-byte locale Bash cannot measure multibyte glyphs as cells.
    if (( ${#rule} != 1 )); then rule=-; degrees=' C'; fi
    if (( ROWS < 20 || COLS < 60 )); then
        local notice='Resize to 60x20 or larger.  q quit'
        (( COLS <= 0 || ROWS <= 0 )) || frame+=${notice:0:COLS}
    else
        # Keep raw device names usable for file I/O. Only their screen copies are escaped.
        for field in CPU_BOOST CPU_DRIVER CPU_GOVERNOR CPU_EPP GPU_POWER_LABEL GPU_TEMP_LABEL GPU_DPM NET_IFACE NET_IP NET_POWERSAVE NET_WIFI_BAND NET_WIFI_CHANNEL STOR_FSTYPE STOR_DISK STOR_SCHED SYS_BOOT_TIME; do
            terminal_literal "${!field}"
            local "$field=$TERM_LITERAL"
        done
        load_avg=$(cpu_load_avg)
        render_header
        if (( FOCUSED_PANEL == 0 )); then render_overview; else render_expanded; fi
        render_statusbar
        render_footer
    fi
    printf '%s' "$frame"
    NEED_REDRAW=0
}

# ── INPUT HANDLER ──
handle_input() {
    local key="$1" seq=""
    if [[ -n "$FOOTER_NOTE" ]]; then FOOTER_NOTE=""; NEED_REDRAW=1; fi   # any key dismisses it
    case "$key" in
        q|Q) RUNNING=0 ;;
        0)   FOCUSED_PANEL=0; PANEL_SCROLL=0; NEED_REDRAW=1 ;;
        [1-6])
            if (( FOCUSED_PANEL == key )); then
                FOCUSED_PANEL=0
            else
                FOCUSED_PANEL="$key"
            fi
            PANEL_SCROLL=0; NEED_REDRAW=1 ;;
        d|D)
            if (( FOCUSED_PANEL )); then
                DETAIL_LEVEL=$((1 - DETAIL_LEVEL)); PANEL_SCROLL=0; NEED_REDRAW=1
            fi ;;
        j|J) if (( FOCUSED_PANEL && PANEL_SCROLL < PANEL_SCROLL_MAX )); then PANEL_SCROLL=$((PANEL_SCROLL + 1)); NEED_REDRAW=1; fi ;;
        k|K) if (( FOCUSED_PANEL && PANEL_SCROLL > 0 )); then PANEL_SCROLL=$((PANEL_SCROLL - 1)); NEED_REDRAW=1; fi ;;
        l|L)
            if (( LOG_ENABLED == 1 )); then
                log_close
            else
                LOG_ENABLED=1
                log_init
            fi
            NEED_REDRAW=1 ;;
        r|R) LAST_COLLECT_MS=0; PROFILE_TICK=0; HARDWARE_TICK=$PROFILE_EVERY ;;
        $'\x1a') suspend_tui ;;   # Ctrl-Z
        +|=) (( INTERVAL < 10 )) && INTERVAL=$((INTERVAL + 1)); NEED_REDRAW=1 ;;
        -)   (( INTERVAL > 1 )) && INTERVAL=$((INTERVAL - 1)); NEED_REDRAW=1 ;;
        $'\e')
            read -rsn1 -t 0.05 seq || true
            case "$seq" in
                "[") swallow_csi ;;                      # arrows, F5-F12, modified keys
                O)   read -rsn1 -t 0.05 seq || true ;;   # SS3: F1-F4 and the keypad
                *)   FOCUSED_PANEL=0; PANEL_SCROLL=0; NEED_REDRAW=1
                     [[ -z "$seq" ]] || handle_input "$seq" ;;
            esac ;;
    esac
    return 0
}

# Hand the shell a restored terminal, then reacquire it after SIGCONT.
suspend_tui() {
    term_restore
    kill -s STOP "$$"
    term_setup
    update_term_size
    return 0
}

# After ESC [, parameter and intermediate bytes run to one final byte (ECMA-48: 0x40-0x7E)
swallow_csi() {
    local b="" code n
    for ((n = 0; n < 16; n++)); do
        read -rsn1 -t 0.05 b || return 0
        printf -v code '%d' "'$b"
        (( code >= 64 && code <= 126 )) && return 0
    done
    return 0
}

# ── CLEANUP ──
# EXIT fires on every path, so preserve the status the script is exiting with
cleanup() {
    local status=$?
    trap - EXIT
    trap '' INT TERM HUP TSTP
    RUNNING=0
    term_restore
    exit "$status"
}

# Signals exit 128+N, the domain ry-install and ry-verify certify
on_signal() {
    local signo=$1
    exit $((128 + signo))
}

# ── MAIN ──
main() {
    terminal_literal "${0##*/}"
    readonly PROG=$TERM_LITERAL
    # A file-size limit should make printf return EFBIG so logging can stop cleanly.
    trap '' XFSZ
    trap cleanup EXIT
    trap 'on_signal 1' HUP
    trap 'on_signal 2' INT
    trap 'on_signal 15' TERM
    parse_args "$@"
    init_colors
    preflight
    discover_hardware
    FOCUSED_PANEL=$START_PANEL
    log_init

    trap 'RESIZE_PENDING=1' WINCH
    term_setup
    trap suspend_tui TSTP

    local now key rc
    while (( RUNNING )); do
        if (( RESIZE_PENDING )); then RESIZE_PENDING=0; update_term_size; fi
        clock_ms
        now=$CLOCK_MS
        if (( LAST_COLLECT_MS == 0 || now < LAST_COLLECT_MS || now - LAST_COLLECT_MS >= INTERVAL * 1000 )); then
            collect_all
            log_row
            LAST_COLLECT_MS=$now
            NEED_REDRAW=1
        fi
        if (( NEED_REDRAW )); then render; fi
        key=""
        if read -rsn1 -t 0.2 key 2>/dev/null; then
            handle_input "$key"
        else
            rc=$?
            # A timeout or signal returns >128. An input disconnect must end the loop.
            (( rc > 128 )) || break
        fi
    done
    return 0
}

main "$@"
