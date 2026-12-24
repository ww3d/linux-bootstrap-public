#!/usr/bin/env bash
# steps.test.sh — tests for the steps of debian-host/bootstrap.sh that edit
# files of the host
#
# Usage (as root): tests/bootstrap/debian-host/steps.test.sh
#
# Needs: openssh-server, git
# shellcheck source=tests/isolate.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../isolate.sh"

SCRIPT="$REPO/bootstrap/debian-host/bootstrap.sh"

# step NAME [VARIABLE=VALUE...]: runs one step of the script
step() { run run_step "$@"; }
run_step() {
    local name=$1 setting
    shift
    load_script "$SCRIPT"
    for setting in HOSTNAME_=ci01 IP=10.31.42.10 CIDR=16 GATEWAY=10.31.0.1 \
                   DNS=10.31.0.1 DOMAIN=example.com INTERFACE=eth0 \
                   BOOTSTRAP_DIR="$REPO" "$@"; do
        declare -g "$setting"
    done
    "$name"
}

# main_script [ARGUMENT...]: runs the whole script; callers stub apt-get to
# fail, so it stops there at the latest
main_script() {
    run bash "$SCRIPT" --hostname=ci01 --ip=10.31.42.10 --cidr=16 --gateway=10.31.0.1 \
        --dns=10.31.0.1 --domain=example.com --interface=eth0 "$@"
}

# kept FILE: a copy of $WORK/before is in one of the backup folders
kept() {
    local copy
    for copy in /var/backups/setup-debian-host/*"$1"; do
        ! cmp -s "$WORK/before" "$copy" || return 0
    done
    return 1
}

test_replaced_files_are_kept() {
    stub hostnamectl
    mkdir -p /etc/network/interfaces.d
    local name file
    for name in hostname:/etc/hosts network:/etc/network/interfaces \
                network:/etc/network/interfaces.d/eth0 dns:/etc/resolv.conf; do
        file=${name#*:}
        printf '127.0.1.1 ci01\nauto eth0\n# my own note\n' > "$WORK/before"
        rm -f "$file"
        cp "$WORK/before" "$file"
        step "step_${name%:*}"
        succeeds
        check_not "$file was not edited" cmp "$WORK/before" "$file"
        check "$file is lost" kept "$file"
    done
}

test_profile_keeps_files_of_the_user() {
    echo 'alias mine=true' > "$WORK/before"
    cp "$WORK/before" /root/.bashrc
    echo 'my notes' > /root/README.md
    step step_default_profile
    succeeds
    check ".bashrc not deployed" cmp "$REPO/templates/default-profile/.bashrc" /root/.bashrc
    check "colorscheme not deployed" test -f /root/.vim/colors/catppuccin_mocha.vim
    check "old .bashrc is lost" kept /root/.bashrc
    check "README.md is lost" grep -qx 'my notes' /root/README.md
}

test_hosts_without_final_newline_keeps_its_last_line() {
    stub hostnamectl
    rm /etc/hosts
    printf '127.0.0.1 localhost\n10.0.0.8 nas' > /etc/hosts
    step step_hostname
    succeeds
    check "last line damaged" grep -qx '10.0.0.8 nas' /etc/hosts
    check "entry missing" grep -qx '10.31.42.10 ci01.example.com ci01' /etc/hosts
}

test_static_config_of_the_installer_is_disabled_as_a_whole() {
    mkdir -p /etc/network/interfaces.d
    cat > /etc/network/interfaces <<'EOF'
source /etc/network/interfaces.d/*

auto eth1
iface eth1 inet static
    address 192.168.7.5/24

# The primary network interface
allow-hotplug eth0
iface eth0 inet static
    address 10.31.99.5/16
    gateway 10.31.0.1

auto eth2
iface eth2 inet dhcp
    metric 200
EOF
    sed -E '/eth0|10\.31\./ s/^/# /' /etc/network/interfaces > "$WORK/expected"
    step step_network
    succeeds
    check "wrong lines disabled" cmp "$WORK/expected" /etc/network/interfaces
}

test_interrupted_clone_is_repeated() {
    local origin="$WORK/origin" target=/opt/linux-bootstrap
    git init --quiet "$origin"
    git -C "$origin" -c user.name=t -c user.email=t@example.com commit --quiet --allow-empty -m t
    # The clone and the script get killed halfway, as by a power cut
    # shellcheck disable=SC2016
    stub git 'mkdir -p "${@: -1}/.git"; kill -KILL $PPID'
    step step_clone_bootstrap BOOTSTRAP_DIR="$target" BOOTSTRAP_REPO="$origin"
    fails
    rm "$WORK/bin/git"
    step step_clone_bootstrap BOOTSTRAP_DIR="$target" BOOTSTRAP_REPO="$origin"
    succeeds
    check "no complete clone" git -C "$target" rev-parse --verify HEAD
    check "clone not readable for everyone" test "$(stat -c %a "$target")" = 755
}

test_failed_clone_leaves_nothing_behind() {
    mkdir /opt/elsewhere
    ln -s /opt/elsewhere /opt/linux-bootstrap
    step step_clone_bootstrap BOOTSTRAP_DIR=/opt/linux-bootstrap BOOTSTRAP_REPO="$WORK/no-such-repo"
    fails
    check "leftovers in /opt" test "$(find /opt -mindepth 1 | wc -l)" -eq 2
}

test_foreign_folder_in_place_of_the_clone_is_kept() {
    mkdir /opt/linux-bootstrap
    echo mine > /opt/linux-bootstrap/notes
    step step_clone_bootstrap BOOTSTRAP_DIR=/opt/linux-bootstrap BOOTSTRAP_REPO="$WORK/no-such-repo"
    fails
    says "is not a clone"
    check "file is lost" test -f /opt/linux-bootstrap/notes
}

test_interrupted_timer_setup_is_repeated() {
    # shellcheck disable=SC2016
    stub systemctl '[[ "$1" != daemon-reload ]] || kill -KILL $PPID'
    step step_sysupdate
    fails
    stub systemctl "echo \"\$*\" >> '$WORK/systemctl'"
    step step_sysupdate
    succeeds
    check "timer not enabled" grep -qx 'enable sysupdate.timer' "$WORK/systemctl"
    check "timer not started" grep -qx 'start sysupdate.timer' "$WORK/systemctl"
    check "sysupdate not installed" test -x /usr/local/bin/sysupdate
}

test_sysupdate_linked_by_hand_still_gets_its_timer() {
    ln -s "$REPO/scripts/sysupdate" /usr/local/bin/sysupdate
    step step_sysupdate
    succeeds
    check "no timer" test -f /etc/systemd/system/sysupdate.timer
}

test_timer_starts_after_its_program_is_installed() {
    # shellcheck disable=SC2016
    stub systemctl '[[ "$1" != *start* && "$*" != *--now* ]] || [[ -x /usr/local/bin/sysupdate ]]'
    step step_sysupdate
    succeeds
}

test_own_sysupdate_of_the_user_is_kept() {
    echo '# my own script' > "$WORK/before"
    cp "$WORK/before" /usr/local/bin/sysupdate
    chmod +x /usr/local/bin/sysupdate
    step step_sysupdate
    succeeds
    check "own script is lost" kept /usr/local/bin/sysupdate
}

test_installed_timer_is_left_alone() {
    step step_sysupdate
    # An admin may have switched the timer off
    stub systemctl 'exit 1'
    step step_sysupdate
    succeeds
    says "already installed"
}

# What a running ssh.service leaves behind and `sshd -T` needs
running_sshd() {
    ssh-keygen -A >/dev/null
    mkdir /run/sshd
}

# effective_root_login: what sshd really uses
effective_root_login() {
    /usr/sbin/sshd -T | sed -n 's/^permitrootlogin //p'
}

test_root_login_setting_beats_other_config_files() {
    running_sshd
    echo 'PermitRootLogin yes' > /etc/ssh/sshd_config.d/50-cloud-init.conf
    printf 'PermitRootLogin yes\nMatch Address 10.9.0.0/16\n    PermitRootLogin no\n' >> /etc/ssh/sshd_config
    cp /etc/ssh/sshd_config "$WORK/before"
    step step_ssh PERMIT_ROOT_LOGIN=no
    step step_ssh PERMIT_ROOT_LOGIN=prohibit-password
    succeeds
    check "sshd uses $(effective_root_login)" test "$(effective_root_login)" = without-password
    check "own rules of the user changed" cmp "$WORK/before" <(tail -n +2 /etc/ssh/sshd_config)
}

test_root_login_setting_works_without_drop_ins() {
    running_sshd
    echo 'PermitRootLogin yes' > /etc/ssh/sshd_config
    step step_ssh PERMIT_ROOT_LOGIN=no
    succeeds
    check "sshd uses $(effective_root_login)" test "$(effective_root_login)" = no
}

test_failed_ssh_reload_is_repeated() {
    running_sshd
    stub systemctl 'exit 1'
    step step_ssh PERMIT_ROOT_LOGIN=no
    fails
    stub systemctl "echo \"\$*\" >> '$WORK/systemctl'"
    step step_ssh PERMIT_ROOT_LOGIN=no
    succeeds
    check "not reloaded" grep -qx 'try-reload-or-restart ssh' "$WORK/systemctl"
}

test_second_run_at_the_same_time_is_refused() {
    stub apt-get "touch '$WORK/$CASE/apt-called'; exit 1"
    exec 8>/run/setup-debian-host.lock
    flock --nonblock 8
    main_script --skip-initial-sysupdate
    exec 8>&-
    fails
    says "another run is in progress"
    check_not "touched the system" test -e "$WORK/$CASE/apt-called"
}

test_strict_umask_of_the_caller_leaves_dns_config_readable() {
    # apt resolves names as the user _apt
    rm -f /etc/resolv.conf
    umask 077
    step step_dns
    umask 022
    succeeds
    check "resolv.conf not readable for everyone" test "$(stat -c %a /etc/resolv.conf)" = 644
}

find_disk_tools() { command -v sfdisk && command -v wipefs; }

test_path_of_plain_su_is_enough() {
    # `su` without `-` keeps the PATH of a normal user
    local path=$PATH
    PATH="$WORK/bin:/usr/bin:/bin"
    step find_disk_tools
    PATH=$path
    succeeds
}

test_interrupted_package_installation_is_finished_first() {
    stub dpkg "[[ \"\$*\" != *'--configure -a' ]] || touch '$WORK/configured'"
    stub apt-get "[[ -e '$WORK/configured' ]] || { echo 'E: dpkg was interrupted'; exit 100; }"
    step step_packages
    succeeds
}

test_package_with_missing_dependency_is_repaired() {
    stub dpkg 'echo "dependency problems prevent configuration"; exit 1'
    stub apt-get "[[ \"\$*\" != *--fix-broken* ]] || touch '$WORK/$CASE/fixed'
        [[ -e '$WORK/$CASE/fixed' ]]"
    step step_packages
    succeeds
}

test_mount_point_that_breaks_fstab_is_refused() {
    stub apt-get "touch '$WORK/$CASE/apt-called'; exit 1"
    local mount
    for mount in '/my data' data '/a|b' /; do
        main_script --with-data-disk --data-mount="$mount"
        fails
        says "--data-mount must be"
    done
    check_not "touched the system" test -e "$WORK/$CASE/apt-called"
}

test_missing_apt_components_are_added() {
    local before after components
    after='main contrib non-free non-free-firmware'
    for before in 'main' 'main non-free-firmware' 'main contrib non-free-firmware' \
                  'non-free-firmware main' "$after"; do
        printf 'Types: deb\nURIs: http://deb.debian.org/debian\nComponents: %s\n' "$before" \
            > /etc/apt/sources.list.d/debian.sources
        step step_apt_sources
        succeeds
        components=$(sed -n 's/^Components: //p' /etc/apt/sources.list.d/debian.sources)
        check "'$before' became '$components'" test "$components" = "$after"
    done
    says "no Debian source lacks"
}

test_missing_apt_components_are_added_to_old_style_sources() {
    local wanted='main contrib non-free non-free-firmware'
    cat > /etc/apt/sources.list <<'EOF'
deb http://deb.debian.org/debian trixie main
deb [signed-by=/a.gpg]  http://security.debian.org\ttrixie-security  main non-free-firmware # note
deb http://mirror.example.com/debian-trixie trixie main non-free-firmware
deb https://repo.example.org/tool/debian trixie main
# deb http://deb.debian.org/debian trixie main
EOF
    sed -i 's/\\t/\t/' /etc/apt/sources.list
    step step_apt_sources
    succeeds
    check "wrong result: $(cat /etc/apt/sources.list)" cmp /etc/apt/sources.list - <<EOF
deb http://deb.debian.org/debian trixie $wanted
deb [signed-by=/a.gpg]  http://security.debian.org	trixie-security $wanted
deb http://mirror.example.com/debian-trixie trixie $wanted
deb https://repo.example.org/tool/debian trixie main
# deb http://deb.debian.org/debian trixie main
EOF
    cp /etc/apt/sources.list "$WORK/before"
    step step_apt_sources
    check "second run changed it" cmp "$WORK/before" /etc/apt/sources.list
}

test_script_can_be_started_as_the_readme_says() {
    # README: sudo bootstrap/<setup>/bootstrap.sh
    run "$SCRIPT" --help
    succeeds
    says "--hostname"
}

test_interface_of_a_container_is_detected_by_its_plain_name() {
    stub ip 'echo "1: lo: <LOOPBACK,UP>"; echo "2: eth0@if5: <BROADCAST,UP>"'
    run detected_interface
    check "detected $OUT" test "$OUT" = eth0
}

detected_interface() {
    load_script "$SCRIPT"
    parse_args --hostname=ci01 --ip=10.31.42.10 --cidr=16 --gateway=10.31.0.1 \
        --dns=10.31.0.1 --domain=example.com
    echo "$INTERFACE"
}

test_malformed_host_and_network_parameters_are_refused() {
    stub apt-get "touch '$WORK/$CASE/apt-called'; exit 1"
    local bad
    # hostnamectl would silently turn "a b" into "ab"
    for bad in '--hostname=a b' --hostname=ci_01 --hostname=-ci --ip=10.31.42 \
               --ip=10.31.42.10/16 --ip=10.31.42.256 --gateway=10.31.0 --cidr=33 --cidr=/16; do
        main_script "$bad"
        fails
        says "${bad%%=*} must be"
    done
    check_not "touched the system" test -e "$WORK/$CASE/apt-called"
}

test_well_formed_parameters_are_accepted() {
    stub apt-get "touch '$WORK/$CASE/apt-called'; exit 1"
    main_script --hostname=CI-01.lab --ip=192.168.0.255 --gateway=10.0.0.1 --cidr=8
    check "refused" test -e "$WORK/$CASE/apt-called"
}

test_only_installed_packages_are_purged() {
    # dpkg-query reads this instead of the packages of the host
    export DPKG_ADMINDIR="$WORK/$CASE/dpkg"
    mkdir "$DPKG_ADMINDIR"
    local entry name want state
    for entry in ntpsec:install:installed ntpsec-ntpdig:install:installed \
                 python3-ntp:deinstall:config-files dhcpcd-base:install:installed; do
        IFS=: read -r name want state <<<"$entry"
        printf 'Package: %s\nStatus: %s ok %s\nArchitecture: all\nVersion: 1\n\n' "$name" "$want" "$state"
    done > "$DPKG_ADMINDIR/status"
    stub apt-get "echo \"\$*\" >> '$WORK/$CASE/apt'"
    step step_timesync
    succeeds
    step step_dhcp_client
    succeeds
    check "wrong packages: $(cat "$WORK/$CASE/apt")" cmp "$WORK/$CASE/apt" - <<'EOF'
purge -y ntpsec ntpsec-ntpdig
purge -y dhcpcd-base
EOF
    : > "$DPKG_ADMINDIR/status"
    step step_dhcp_client
    unset DPKG_ADMINDIR
    succeeds
    says "no DHCP client packages installed"
}

test_disks_of_the_root_filesystem_are_no_data_disks() {
    stub findmnt 'echo /dev/md0'
    # Root on a RAID of two disks, sdb is free
    # shellcheck disable=SC2016
    stub lsblk '[[ "$1" == *s* ]] || { printf "sda disk\nsdb disk\nsdc disk\nsr0 rom\n"; exit; }
        printf "md0 raid1\nsda2 part\nsda disk\nsdc2 part\nsdc disk\n"'
    step get_data_disks
    check "found: $OUT" test "$OUT" = /dev/sdb
    # Root on something without a disk, as in a container
    # shellcheck disable=SC2016
    stub lsblk '[[ "$1" != *s* ]] || exit 32; echo "sdb disk"'
    step get_data_disks
    check "found: $OUT" test "$OUT" = /dev/sdb
}

test_second_run_makes_no_backup() {
    step step_default_profile
    rm /root/.profile-installed
    step step_default_profile
    succeeds
    check_not "backup without a change" test -e /var/backups/setup-debian-host
}

run_tests
