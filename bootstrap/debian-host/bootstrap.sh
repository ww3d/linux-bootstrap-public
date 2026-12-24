#!/usr/bin/env bash
# ==============================================================================
# setup-debian-host.sh — Debian 13 (Trixie) post-install provisioning
#
# Usage:
#   wget -O /root/provision.sh https://raw.githubusercontent.com/ww3d/linux-bootstrap-public/main/bootstrap/debian-host/bootstrap.sh &&
#   bash /root/provision.sh --hostname=ci01 --ip=10.31.42.10 --cidr=16 \
#                          --gateway=10.31.0.1 --dns=10.31.0.1 \
#                          --domain=internal.example.com \
#                          --with-data-disk
#
# Required: --hostname --ip --cidr --gateway --dns --domain
# Optional: --timezone (default Europe/Berlin)
#           --interface (default: first non-loopback interface)
#           --permit-root-login yes|prohibit-password|no  (default prohibit-password)
#           --with-data-disk        (provision data disk(s) if present)
#           --data-disk PATH        (default: auto-detect all non-system disks)
#           --data-fs xfs|ext4      (default xfs)
#           --data-mount PATH       (first disk default /data; further: /data2, /data3, ...)
#           --with-powershell       (install pwsh)
#           --skip-initial-sysupdate (don't run sysupdate after install; default: run)
# ==============================================================================
set -euo pipefail

# Do not depend on the shell of the caller: a strict umask would hide
# /etc/resolv.conf from apt, and `su` without `-` leaves out the sbin folders.
umask 022
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

# ---------- Defaults -----------------------------------------------------------
TIMEZONE="Europe/Berlin"
INTERFACE=""
PERMIT_ROOT_LOGIN="prohibit-password"
WITH_DATA_DISK=0
DATA_DISK=""
DATA_FS="xfs"
DATA_MOUNT="/data"
WITH_POWERSHELL=0
SKIP_INITIAL_SYSUPDATE=0

BOOTSTRAP_REPO="https://github.com/ww3d/linux-bootstrap-public.git"
BOOTSTRAP_DIR="/opt/linux-bootstrap"

LOGFILE="/var/log/setup-debian-host.log"
HISTORYFILE="/var/log/setup-debian-host.history"
BACKUP_DIR="/var/backups/setup-debian-host/$(date -u +%Y-%m-%dT%H%M%SZ)"

HOSTNAME_=""
IP=""
CIDR=""
GATEWAY=""
DNS=""
DOMAIN=""

# ---------- Helpers ------------------------------------------------------------
RED='\033[0;31m'; GRN='\033[0;32m'; YLW='\033[0;33m'; BLU='\033[0;34m'; RST='\033[0m'

log()  { printf '%b\n' "${BLU}[$(date +%H:%M:%S)]${RST} $*"; }
ok()   { printf '%b\n' "${GRN}  ✓${RST} $*"; }
skip() { printf '%b\n' "${YLW}  ~${RST} $* ${YLW}(already done)${RST}"; }
err()  { printf '%b\n' "${RED}  ✗${RST} $*" >&2; }
die()  { err "$*"; exit 1; }
step() { printf '\n%b\n' "${BLU}== $* ==${RST}"; }

# Keeps a file as it was before this run, in one folder per run. Not next to the
# file: ifupdown would read a copy in interfaces.d as well.
backup() {
    [[ -e "$1" && ! -e "$BACKUP_DIR$1" ]] || return 0
    (umask 077 && mkdir -p "$BACKUP_DIR") || return 1
    # -L: behind a symlink, the content is what gets overwritten
    cp -pL --parents -- "$1" "$BACKUP_DIR" || return 1
    log "old $1 kept in $BACKUP_DIR"
}

# edit FILE SED-ARGUMENT...
edit() {
    local file=$1
    shift
    backup "$file" && sed -i "$@" "$file"
}

# append_line FILE LINE: without a final newline in FILE, its last line and the
# new one would end up as one
append_line() {
    backup "$1" || return 1
    if [[ -s "$1" && -n "$(tail -c 1 "$1")" ]]; then printf '\n' >> "$1"; fi
    printf '%s\n' "$2" >> "$1"
}

usage() { sed -n '2,/^# ===/p' "$0" | sed 's/^# \?//; $d'; exit 0; }

require_root() {
    [[ $EUID -eq 0 ]] || die "must run as root"
}

# Two runs at once break each other's apt and clone steps
require_single_run() {
    exec 9>/run/setup-debian-host.lock
    flock --nonblock 9 || die "another run is in progress"
}

setup_logging() {
    local args=$1
    # History: one line per run with timestamp + arguments
    printf '%s  pid=%d  args: %s\n' "$(date -Iseconds)" "$$" "$args" >> "$HISTORYFILE"
    # Tee all subsequent stdout+stderr to the log file (append).
    # Use `less -R $LOGFILE` to view with ANSI colors preserved.
    exec > >(tee -a "$LOGFILE") 2>&1
    log "Logging to $LOGFILE  (history: $HISTORYFILE)"
}

# ---------- Argument parsing ---------------------------------------------------
parse_args() {
    local arg
    for arg in "$@"; do
        case "$arg" in
            --hostname=*)    HOSTNAME_="${arg#*=}" ;;
            --ip=*)          IP="${arg#*=}" ;;
            --cidr=*)        CIDR="${arg#*=}" ;;
            --gateway=*)     GATEWAY="${arg#*=}" ;;
            --dns=*)         DNS="${arg#*=}" ;;
            --domain=*)      DOMAIN="${arg#*=}" ;;
            --timezone=*)    TIMEZONE="${arg#*=}" ;;
            --interface=*)   INTERFACE="${arg#*=}" ;;
            --permit-root-login=*) PERMIT_ROOT_LOGIN="${arg#*=}" ;;
            --with-data-disk)        WITH_DATA_DISK=1 ;;
            --data-disk=*)   DATA_DISK="${arg#*=}" ;;
            --data-fs=*)     DATA_FS="${arg#*=}" ;;
            --data-mount=*)  DATA_MOUNT="${arg#*=}" ;;
            --with-powershell)       WITH_POWERSHELL=1 ;;
            --skip-initial-sysupdate) SKIP_INITIAL_SYSUPDATE=1 ;;
            -h|--help)       usage ;;
            *) die "unknown argument: $arg (try --help)" ;;
        esac
    done

    local missing=()
    [[ -z "$HOSTNAME_" ]] && missing+=("--hostname")
    [[ -z "$IP"        ]] && missing+=("--ip")
    [[ -z "$CIDR"      ]] && missing+=("--cidr")
    [[ -z "$GATEWAY"   ]] && missing+=("--gateway")
    [[ -z "$DNS"       ]] && missing+=("--dns")
    [[ -z "$DOMAIN"    ]] && missing+=("--domain")
    [[ ${#missing[@]} -gt 0 ]] && die "missing required: ${missing[*]}"

    local label='[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?'
    local octet='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
    [[ "$HOSTNAME_" =~ ^$label(\.$label)*$ ]] || die "--hostname must be letters, digits and inner hyphens"
    [[ "$IP" =~ ^$octet(\.$octet){3}$ ]] || die "--ip must be an IPv4 address without prefix length"
    [[ "$GATEWAY" =~ ^$octet(\.$octet){3}$ ]] || die "--gateway must be an IPv4 address"
    [[ "$CIDR" =~ ^([1-9]|[12][0-9]|3[0-2])$ ]] || die "--cidr must be a number from 1 to 32"
    [[ "$DATA_FS" =~ ^(xfs|ext4)$ ]] || die "--data-fs must be xfs or ext4"
    # It goes into /etc/fstab, where a space ends the field
    [[ "$DATA_MOUNT" =~ ^/[^[:space:]\\\|]+$ ]] \
        || die "--data-mount must be an absolute path without spaces, backslashes or |"
    [[ "$PERMIT_ROOT_LOGIN" =~ ^(yes|prohibit-password|no)$ ]] \
        || die "--permit-root-login must be yes, prohibit-password, or no"

    if [[ -z "$INTERFACE" ]]; then
        # Containers and VLANs show up as eth0@if5; the name ends at the @
        INTERFACE=$(ip -o link show | awk -F'[:@] *' '$2 != "lo" {print $2; exit}')
        [[ -n "$INTERFACE" ]] || die "could not auto-detect network interface"
    fi
}

# ---------- Steps --------------------------------------------------------------

step_packages() {
    step "Core packages"
    local pkgs=(openssh-server vim-nox nano sudo wget ca-certificates systemd-timesyncd git unzip)
    [[ "$WITH_DATA_DISK" -eq 1 && "$DATA_FS" == "xfs" ]] && pkgs+=(xfsprogs)
    # apt refuses to work after an installation that was cut off. What cannot be
    # repaired here makes the installation below fail.
    DEBIAN_FRONTEND=noninteractive dpkg --force-confdef --force-confold --configure -a >/dev/null \
        || DEBIAN_FRONTEND=noninteractive apt-get --fix-broken install -y >/dev/null \
        || err "some packages are still broken"
    DEBIAN_FRONTEND=noninteractive apt-get install -y "${pkgs[@]}" >/dev/null
    ok "installed: ${pkgs[*]}"
}

step_timezone() {
    step "Timezone"
    local current
    current=$(timedatectl show -p Timezone --value 2>/dev/null || true)
    if [[ "$current" == "$TIMEZONE" ]]; then
        skip "timezone $TIMEZONE"
    else
        timedatectl set-timezone "$TIMEZONE"
        ok "set to $TIMEZONE"
    fi
}

step_timesync() {
    step "Time sync"

    # Ensure systemd-timesyncd is the active time daemon. The package itself
    # is installed in step_packages; here we enable + start the service and
    # remove any leftover ntpsec stack from the Debian installer (which would
    # otherwise fight timesyncd over which daemon manages the clock).
    if systemctl is-active --quiet systemd-timesyncd.service; then
        skip "systemd-timesyncd already active"
    else
        systemctl enable --now systemd-timesyncd.service >/dev/null 2>&1
        ok "enabled and started systemd-timesyncd"
    fi

    local ntpsec_pkgs=(ntpsec ntpsec-ntpdate ntpsec-ntpdig python3-ntp)
    local installed=()
    local pkg
    for pkg in "${ntpsec_pkgs[@]}"; do
        if grep -q '^install ok installed' < <(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null); then
            installed+=("$pkg")
        fi
    done

    if [[ ${#installed[@]} -gt 0 ]]; then
        DEBIAN_FRONTEND=noninteractive apt-get purge -y "${installed[@]}" >/dev/null
        ok "purged ntpsec stack: ${installed[*]}"
    else
        skip "no ntpsec packages installed"
    fi
}

step_hostname() {
    step "Hostname"
    local current
    current=$(hostnamectl hostname)
    if [[ "$current" == "$HOSTNAME_" ]]; then
        skip "hostname $HOSTNAME_"
    else
        hostnamectl set-hostname "$HOSTNAME_"
        ok "set to $HOSTNAME_"
    fi

    local hosts_line="$IP $HOSTNAME_.$DOMAIN $HOSTNAME_"
    if grep -qF "$hosts_line" /etc/hosts; then
        skip "/etc/hosts: $hosts_line"
    else
        # Remove any previous line for this hostname, then append
        edit /etc/hosts "/[[:space:]]$HOSTNAME_\(\.\|[[:space:]]\|$\)/d"
        append_line /etc/hosts "$hosts_line"
        ok "/etc/hosts: $hosts_line"
    fi

    # Remove the Debian installer's `127.0.1.1 <hostname>` placeholder line.
    # On a host with a real static IP this loopback shadow is more hindrance
    # than help: `getent hosts $(hostname)` would return 127.0.1.1 instead of
    # the real address. The authoritative `$IP $HOSTNAME_` entry above is
    # enough to satisfy gethostbyname() callers like sendmail or Java apps.
    if grep -qE '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
        edit /etc/hosts -E '/^127\.0\.1\.1[[:space:]]/d'
        ok "removed 127.0.1.1 placeholder from /etc/hosts"
    else
        skip "no 127.0.1.1 placeholder in /etc/hosts"
    fi

    # Ensure the 127.0.0.1 loopback line includes localhost.localdomain.
    # Debian's default is just `127.0.0.1 localhost`, but the FQDN form is
    # what some apps (mail daemons, Java JNDI) expect when resolving the
    # localhost name. Three cases: already correct → skip; line exists but
    # without localhost.localdomain → prepend the alias; line missing → add.
    if grep -qE '^127\.0\.0\.1[[:space:]]+.*localhost\.localdomain' /etc/hosts; then
        skip "/etc/hosts: 127.0.0.1 already maps to localhost.localdomain"
    elif grep -qE '^127\.0\.0\.1[[:space:]]' /etc/hosts; then
        edit /etc/hosts -E 's|^(127\.0\.0\.1[[:space:]]+)|\1localhost.localdomain |'
        ok "/etc/hosts: added localhost.localdomain alias to 127.0.0.1"
    else
        append_line /etc/hosts "127.0.0.1 localhost.localdomain localhost"
        ok "/etc/hosts: added 127.0.0.1 localhost.localdomain localhost"
    fi
}

step_network() {
    step "Network ($INTERFACE)"
    local iface_file="/etc/network/interfaces.d/$INTERFACE"
    local desired
    desired=$(cat <<EOF
auto $INTERFACE
iface $INTERFACE inet static
    address $IP/$CIDR
    gateway $GATEWAY
EOF
)
    if [[ -f "$iface_file" ]] && diff -q <(printf '%s\n' "$desired") "$iface_file" >/dev/null; then
        skip "drop-in $iface_file"
    else
        backup "$iface_file"
        printf '%s\n' "$desired" > "$iface_file"
        ok "wrote $iface_file (active after next reboot or 'systemctl restart networking')"
    fi

    # Disable any leftover top-level $INTERFACE config in /etc/network/interfaces.
    # Debian's installer typically writes `allow-hotplug eth0` + `iface eth0 inet dhcp`
    # which would fight our drop-in at boot (ifupdown's behavior on duplicate
    # iface definitions is undefined).
    local main_cfg=/etc/network/interfaces
    if [[ -f "$main_cfg" ]] && grep -qE "^[[:space:]]*(auto|allow-hotplug|iface)[[:space:]]+$INTERFACE([[:space:]]|$)" "$main_cfg"; then
        # Together with the option lines below `iface`: left alone, ifupdown would
        # read them as options of the interface above.
        backup "$main_cfg"
        cp -p "$main_cfg" "$main_cfg.new"
        awk -v dev="$INTERFACE" '
            $1 ~ /^(auto|allow-.+|iface|mapping|rename|source|source-directory|no-auto-down|no-scripts)$/ {
                ours = $1 ~ /^(auto|allow-hotplug|iface)$/ && $2 == dev
            }
            ours && $1 ~ /^[^#]/ { print "# " $0; next }
            { print }
        ' "$main_cfg" > "$main_cfg.new"
        mv "$main_cfg.new" "$main_cfg"
        ok "commented out leftover $INTERFACE entries in $main_cfg"
    else
        skip "no active $INTERFACE entries in $main_cfg"
    fi
}

step_dhcp_client() {
    step "DHCP client cleanup"

    # Static IP configurations don't need a DHCP daemon. The Debian installer
    # leaves dhcpcd active by default, which then overwrites /etc/resolv.conf
    # at lease renew time with its own template-driven version. Purge it so
    # step_dns is the final authority on /etc/resolv.conf.
    local dhcp_pkgs=(dhcpcd-base dhcpcd5)
    local installed=()
    local pkg
    for pkg in "${dhcp_pkgs[@]}"; do
        if grep -q '^install ok installed' < <(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null); then
            installed+=("$pkg")
        fi
    done

    if [[ ${#installed[@]} -gt 0 ]]; then
        DEBIAN_FRONTEND=noninteractive apt-get purge -y "${installed[@]}" >/dev/null
        ok "purged DHCP client: ${installed[*]}"
    else
        skip "no DHCP client packages installed"
    fi
}

step_dns() {
    step "DNS"
    local desired
    desired=$(cat <<EOF
nameserver $DNS
search $DOMAIN
EOF
)
    # Don't fight systemd-resolved if it's the owner
    if [[ -L /etc/resolv.conf ]]; then
        skip "/etc/resolv.conf is managed (symlink) — adjust via /etc/systemd/resolved.conf instead"
    elif diff -q <(printf '%s\n' "$desired") /etc/resolv.conf >/dev/null 2>&1; then
        skip "DNS config"
    else
        backup /etc/resolv.conf
        printf '%s\n' "$desired" > /etc/resolv.conf
        ok "wrote /etc/resolv.conf"
    fi
}

step_ssh() {
    step "SSH (PermitRootLogin $PERMIT_ROOT_LOGIN)"
    # sshd takes the first value it reads, and Debian's sshd_config includes the
    # drop-ins near its top. So the setting has to be the very first line.
    local cfg=/etc/ssh/sshd_config
    local desired="PermitRootLogin $PERMIT_ROOT_LOGIN"
    if [[ "$(head -n 1 "$cfg")" == "$desired" ]]; then
        skip "$desired"
    else
        # Replace the line of an earlier run, otherwise insert one
        edit "$cfg" -e "1s/^PermitRootLogin .*/$desired/;t" -e "1i $desired"
        ok "$desired"
    fi
    # On every run: an earlier one may have stopped before this line
    systemctl try-reload-or-restart ssh
}

step_apt_sources() {
    step "APT sources (contrib non-free non-free-firmware)"
    local wanted="main contrib non-free non-free-firmware"
    local space='[[:space:]]+' word='[^[:space:]]+'
    local known='(main|contrib|non-free|non-free-firmware)'
    local tail="$known($space$known)*[[:space:]]*(\#.*)?$"
    # Other sources have no such components. Debian's own are on debian.org; only
    # a mirror of Debian has non-free-firmware.
    local list="/debian\.org|non-free-firmware/ {
        /${space}main([[:space:]]|$)/ s#^(deb(-src)?($space\[[^]]*\])?$space$word$space$word)$space$tail#\1 $wanted#
    }"
    local sources="/${space}main([[:space:]]|$)/ s#^Components:[[:space:]]*$tail#Components: $wanted#"
    local changed=0 file edits
    for file in /etc/apt/sources.list /etc/apt/sources.list.d/debian.sources; do
        edits=$list
        [[ "$file" == *.sources ]] && edits=$sources
        [[ -f "$file" ]] || continue
        cmp -s "$file" <(sed -E "$edits" "$file") && continue
        edit "$file" -E "$edits"
        changed=1
    done
    if [[ "$changed" -eq 1 ]]; then
        apt-get update >/dev/null
        ok "components added, apt cache refreshed"
    else
        skip "no Debian source lacks contrib or non-free"
    fi
}

step_clone_bootstrap() {
    step "linux-bootstrap repo"
    if [[ -d "$BOOTSTRAP_DIR/.git" ]]; then
        skip "$BOOTSTRAP_DIR already cloned"
        return
    fi
    # Cloned next to it and moved: an interrupted clone would count as done
    local tmp target
    target=$(realpath -m "$BOOTSTRAP_DIR")
    [[ -z "$(ls -A "$target" 2>/dev/null)" ]] || die "$target exists, but is not a clone"
    tmp=$(mktemp -d "$target.XXXXXX")
    git clone --depth=1 "$BOOTSTRAP_REPO" "$tmp/repo" || { rm -rf "$tmp"; die "cloning $BOOTSTRAP_REPO failed"; }
    mv -T "$tmp/repo" "$target"
    rmdir "$tmp"
    ok "cloned $BOOTSTRAP_REPO → $BOOTSTRAP_DIR"
}

step_default_profile() {
    step "Default profile"
    local src="$BOOTSTRAP_DIR/templates/default-profile"
    local marker=/root/.profile-installed

    if [[ ! -d "$src" ]]; then
        err "$src not found — if $BOOTSTRAP_DIR is an interrupted clone, remove it and re-run"
        return 1
    fi
    if [[ -f "$marker" ]]; then
        skip "profile already deployed (delete $marker to redeploy)"
        return
    fi
    local file
    while IFS= read -r file; do
        cmp -s "$src/$file" "/root/$file" || backup "/root/$file"
        mkdir -p "$(dirname "/root/$file")"
        cp "$src/$file" "/root/$file"
    done < <(cd "$src" && find . -type f ! -path ./README.md -printf '%P\n')
    date -Iseconds > "$marker"
    ok "deployed from $src"
}

step_powershell() {
    [[ "$WITH_POWERSHELL" -eq 0 ]] && return
    step "PowerShell"
    if command -v pwsh >/dev/null 2>&1; then
        skip "pwsh already installed"
        return
    fi
    local tmp
    tmp=$(mktemp -d)
    # /etc/os-release exists on the target host only; nothing to follow here.
    # shellcheck disable=SC1091
    source /etc/os-release
    wget -q "https://packages.microsoft.com/config/debian/${VERSION_ID}/packages-microsoft-prod.deb" -O "$tmp/ms.deb"
    dpkg -i "$tmp/ms.deb" >/dev/null
    rm -rf "$tmp"
    apt-get update >/dev/null
    DEBIAN_FRONTEND=noninteractive apt-get install -y powershell >/dev/null
    ok "pwsh installed ($(pwsh -Version))"
}

step_sysupdate() {
    step "sysupdate (linux-bootstrap timer)"
    if [[ -x /usr/local/bin/sysupdate && -f /etc/systemd/system/sysupdate.timer ]]; then
        skip "sysupdate already installed"
        return
    fi
    local installer="$BOOTSTRAP_DIR/bootstrap/sysupdate-timer/bootstrap.sh"
    if [[ -x "$installer" ]]; then
        backup /usr/local/bin/sysupdate
        "$installer"
        ok "sysupdate + timer installed"
    else
        err "$installer not found"
        return 1
    fi
}

step_initial_sysupdate() {
    [[ "$SKIP_INITIAL_SYSUPDATE" -eq 1 ]] && return
    step "Initial sysupdate run"

    if [[ ! -x /usr/local/bin/sysupdate ]]; then
        err "sysupdate not installed — step_sysupdate must have run first"
        return 1
    fi

    # One-shot marker: subsequent provisioning re-runs won't trigger another
    # full sysupdate cycle; the systemd timer takes over from here.
    local marker=/var/log/setup-debian-host.initial-sysupdate
    if [[ -f "$marker" ]]; then
        skip "initial sysupdate already ran on $(cat "$marker")"
        return
    fi

    log "Running sysupdate (this may take a few minutes on a fresh install)..."
    if /usr/local/bin/sysupdate; then
        date -Iseconds > "$marker"
        ok "initial sysupdate complete"
    else
        err "sysupdate exited non-zero — re-run manually: sysupdate"
        return 1
    fi
}

disk_in_use() {
    # Returns 0 (true) if the disk or any of its partitions is mounted
    # anywhere, or used as swap. Last-line-of-defense safety check.
    local disk=$1
    # Check mountpoints (disk + all children). Any non-whitespace line = in use,
    # and so is a disk that lsblk cannot read.
    local mounts
    mounts=$(lsblk -nro MOUNTPOINT "$disk") || return 0
    [[ "$mounts" =~ [^[:space:]] ]] && return 0
    # Check swap usage
    if grep -qxE "${disk}[0-9p]*" < <(awk '{print $1}' /proc/swaps 2>/dev/null); then
        return 0
    fi
    return 1
}

get_data_disks() {
    # Explicit --data-disk overrides auto-detection
    if [[ -n "$DATA_DISK" ]]; then
        printf '%s\n' "$DATA_DISK"
        return
    fi
    # Find disks that the root filesystem lives on. NOTE: -l (list) is critical;
    # without it, lsblk -s emits tree characters (└─) that corrupt awk parsing.
    local root_disks=()
    while IFS= read -r line; do
        [[ -n "$line" ]] && root_disks+=("$line")
    done < <(lsblk -nslo NAME,TYPE "$(findmnt -no SOURCE /)" 2>/dev/null \
             | awk '$2 == "disk" {print "/dev/" $1}' | sort -u)
    # All physical disks minus root disks
    local all_disks=()
    while IFS= read -r line; do
        [[ -n "$line" ]] && all_disks+=("$line")
    done < <(lsblk -nd -o NAME,TYPE | awk '$2 == "disk" {print "/dev/" $1}')

    local d r is_root
    for d in "${all_disks[@]}"; do
        is_root=0
        for r in "${root_disks[@]}"; do
            [[ "$d" == "$r" ]] && is_root=1 && break
        done
        [[ "$is_root" -eq 0 ]] && printf '%s\n' "$d"
    done
}

require_empty_disk() {
    # Returns 0 only if the disk is provably empty: nothing on top of it
    # (partition, LVM, RAID, LUKS) and no signature. A failing tool counts as
    # "not empty".
    local disk=$1
    local found offset rc

    found=$(lsblk -nrpo NAME "$disk" | tail -n +2 | paste -sd ' ') || found="unknown content (lsblk failed)"
    if [[ -z "$found" ]]; then
        found=$(wipefs --no-act --noheadings --output TYPE "$disk" | paste -sd ' ') \
            || found="unknown content (wipefs failed)"
    fi
    if [[ -z "$found" ]]; then
        # The first partition starts at 1 MiB, on old disks at sector 63. A
        # signature there is a filesystem whose partition table got lost.
        for offset in 0 32256 1048576; do
            rc=0
            found=$(blkid --probe --offset "$offset" "$disk") || rc=$?
            # 2 = nothing found; anything else is a hit, an ambiguous hit or an error
            [[ "$rc" -eq 2 ]] && continue
            found="a signature at byte $offset (${found:-blkid exit code $rc})"
            break
        done
    fi
    [[ -z "$found" ]] && return 0

    err "$disk: SAFETY ABORT — not empty, found: $found. Nothing was changed, manual review needed"
    return 1
}

find_data_mount() {
    # Prints "DEVICE MOUNT_POINT" if the disk is mounted as a data disk: at the
    # given mount point or, because sdX names can swap between boots, at that of
    # another data disk.
    local disk=$1
    local wanted base devices source target
    wanted=$(realpath -m "$2")
    base=$(realpath -m "$DATA_MOUNT")
    devices=$(lsblk -nrpo NAME "$disk") || return 1
    while read -r source target; do
        if [[ "$target" == "$wanted" || "$target" =~ ^"$base"[0-9]*$ ]] \
            && grep -qxF -- "$source" <<<"$devices"; then
            printf '%s %s\n' "$source" "$target"
            return
        fi
    done < <(findmnt -nro SOURCE,TARGET)
}

first_partition() {
    # Prints the device of partition number 1, nothing if there is none. Its name
    # depends on the kind of disk (sdb1, mmcblk0p1), so ask the kernel for it.
    local file
    for file in "/sys/class/block/$(basename "$1")"/*/partition; do
        if [[ -e "$file" && "$(<"$file")" == 1 ]]; then
            printf '/dev/%s\n' "$(basename "$(dirname "$file")")"
        fi
    done
}

# Runs as a condition ("if ! provision_disk"), where bash ignores set -e: every
# command that can fail needs its own "|| return 1".
provision_disk() {
    local disk=$1
    local mount_point=$2
    local part mounted other

    if [[ ! -b "$disk" ]]; then
        err "$disk not present"
        return 1
    fi
    # A link such as /dev/disk/by-id/... becomes the kernel name
    disk=$(realpath "$disk") || return 1
    part=$(first_partition "$disk")

    mounted=$(find_data_mount "$disk" "$mount_point") || return 1
    if [[ -n "$mounted" ]]; then
        # A previous run finished this disk
        read -r part mount_point <<<"$mounted"
    elif disk_in_use "$disk"; then
        # SAFETY: never touch a disk that's mounted or used as swap, regardless
        # of what detection said. Last line of defense against bugs above.
        err "$disk: SAFETY ABORT — disk or one of its partitions is swap-active or mounted, but not at $mount_point"
        return 1
    elif other=$(findmnt -nro SOURCE --mountpoint "$mount_point"); then
        err "$disk: SAFETY ABORT — $mount_point is already in use by $other"
        return 1
    fi

    # 1. Partition and format, only if the disk is empty. An existing first
    # partition is never formatted, only checked below.
    if [[ -z "$part" ]]; then
        require_empty_disk "$disk" || return 1
        log "Partitioning $disk (GPT, single partition)"
        sfdisk --label gpt "$disk" >/dev/null <<<",,L" || { err "$disk: partitioning failed"; return 1; }
        partprobe "$disk" 2>/dev/null || true
        udevadm settle 2>/dev/null || true
        part=$(first_partition "$disk")
        [[ -b "$part" ]] || { err "$disk: first partition still not present after sfdisk + udevadm settle"; return 1; }
        ok "$disk: partitioned"

        log "Formatting $part as $DATA_FS"
        local mkfs=(mkfs.ext4 -F)
        [[ "$DATA_FS" == "xfs" ]] && mkfs=(mkfs.xfs -f)
        "${mkfs[@]}" -L "data$(basename "$disk")" "$part" >/dev/null \
            || { err "$part: ${mkfs[0]} failed"; return 1; }
        ok "$part: formatted as $DATA_FS"
    fi

    # 2. Check the filesystem
    local current_fs
    current_fs=$(blkid -s TYPE -o value "$part" || true)
    if [[ "$current_fs" != "$DATA_FS" ]]; then
        err "$part: SAFETY ABORT — has ${current_fs:-no known filesystem}, not $DATA_FS, refusing to format (manual review needed)"
        return 1
    fi

    # 3. Mount point + fstab
    mkdir -p "$mount_point" || return 1
    local uuid
    uuid=$(blkid -s UUID -o value "$part") || { err "$part: has no UUID"; return 1; }
    local fstab_line="UUID=$uuid  $mount_point  $DATA_FS  defaults,noatime  0 2"

    # Matches UUID=, LABEL= and device entries alike, but not comments
    other=$(findmnt --fstab -nro TARGET --source "$part" || true)
    if [[ -n "$other" && "$(realpath -m "$other")" == "$(realpath -m "$mount_point")" ]]; then
        skip "fstab entry for $part"
    elif [[ -n "$other" ]]; then
        err "$part: SAFETY ABORT — /etc/fstab mounts it at $other, not at $mount_point"
        return 1
    else
        edit /etc/fstab "\|[[:space:]]${mount_point}[[:space:]]|d" || return 1
        append_line /etc/fstab "$fstab_line" || return 1
        ok "fstab entry: $part → $mount_point"
    fi

    systemctl daemon-reload || return 1
    if [[ -n "$mounted" ]]; then
        skip "$mount_point already mounted"
    else
        mount "$mount_point" || { err "$part: mounting at $mount_point failed"; return 1; }
        ok "$mount_point mounted"
    fi
}

step_data_disk() {
    [[ "$WITH_DATA_DISK" -eq 0 ]] && return
    step "Data disk(s)"

    # Show all physical disks for awareness
    log "Available physical disks:"
    lsblk -d -n -o NAME,SIZE,MODEL,TYPE | awk '$NF == "disk" {sub(/disk$/,""); print "    /dev/" $0}'

    local disks=()
    while IFS= read -r line; do
        [[ -n "$line" ]] && disks+=("$line")
    done < <(get_data_disks)

    if [[ ${#disks[@]} -eq 0 ]]; then
        skip "no data disks found (system disk excluded automatically)"
        return
    fi

    log "Will provision: ${disks[*]}"

    local i=1 d mount_point
    for d in "${disks[@]}"; do
        if [[ $i -eq 1 ]]; then
            mount_point="$DATA_MOUNT"
        else
            mount_point="${DATA_MOUNT}${i}"
        fi
        printf '\n'
        log "--- Disk $i/${#disks[@]}: $d → $mount_point ---"
        if ! provision_disk "$d" "$mount_point"; then
            err "skipped $d (continuing with remaining disks)"
        fi
        i=$((i + 1))
    done

    # SSD TRIM timer (no-op on rotational disks)
    systemctl enable --now fstrim.timer >/dev/null 2>&1 || true
}

# ---------- Main ---------------------------------------------------------------
main() {
    local original_args="$*"
    parse_args "$@"
    require_root
    require_single_run
    setup_logging "$original_args"

    log "Provisioning $HOSTNAME_ ($IP/$CIDR via $INTERFACE)"
    log "Domain: $DOMAIN | DNS: $DNS | Gateway: $GATEWAY"
    log "SSH root login: $PERMIT_ROOT_LOGIN"
    if [[ $WITH_DATA_DISK -eq 1 ]]; then
        log "Data disk: $DATA_FS @ $DATA_MOUNT ($([[ -n "$DATA_DISK" ]] && echo "$DATA_DISK" || echo 'auto-detect all non-system disks'))"
    else
        log "Data disk: no"
    fi
    log "PowerShell: $([[ $WITH_POWERSHELL -eq 1 ]] && echo yes || echo no)"
    log "Initial sysupdate: $([[ $SKIP_INITIAL_SYSUPDATE -eq 0 ]] && echo yes || echo no)"

    apt-get update >/dev/null

    step_packages
    step_timezone
    step_timesync
    step_hostname
    step_network
    step_dhcp_client
    step_dns
    step_ssh
    step_apt_sources
    step_clone_bootstrap
    step_default_profile
    step_powershell
    step_sysupdate
    step_data_disk
    # Last: it fails if any package source is down, which must not stop the rest
    step_initial_sysupdate

    printf '\n%b\n' "${GRN}=== provisioning complete ===${RST}"
    log "Reboot recommended to apply hostname and network changes:"
    log "  systemctl reboot"
}

main "$@"
