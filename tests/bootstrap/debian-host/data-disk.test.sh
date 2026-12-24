#!/usr/bin/env bash
# data-disk.test.sh — tests for the data disk step of debian-host/bootstrap.sh
#
# Usage (as root): tests/bootstrap/debian-host/data-disk.test.sh [bootstrap.sh]
#
# Needs: xfsprogs, e2fsprogs, lvm2, cryptsetup-bin, fdisk, parted
#
# Works only on loop devices backed by image files in its own temp directory.
# It runs in a private mount namespace with copies of /etc and /run, so mounts
# and fstab edits never reach the host.
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
SCRIPT=$(realpath "${1:-$REPO/bootstrap/debian-host/bootstrap.sh}")

[[ $EUID -eq 0 ]] || { echo "must run as root (loop devices, mounts)" >&2; exit 1; }
if [[ -z "${DATA_DISK_TEST_NS:-}" ]]; then
    exec env DATA_DISK_TEST_NS=1 unshare --mount "$0" "$@"
fi

WORK=$(mktemp -d)
export BLKID_FILE="$WORK/blkid.tab"
LOOPS=()
FAILED=0
PASSED=0

cleanup() {
    local loop
    trap '' INT TERM
    umount --recursive "$WORK" 2>/dev/null || true
    for loop in "${LOOPS[@]}"; do losetup --detach "$loop" || true; done
    umount /etc /run || true
    umount "$WORK" || true
    rm -rf "$WORK"
}
trap cleanup EXIT

isolate_host() {
    mount --bind "$WORK" "$WORK"
    mkdir "$WORK/etc" "$WORK/run" "$WORK/bin"
    cp -a /etc/. "$WORK/etc"
    mount --bind "$WORK/etc" /etc
    mount --bind "$WORK/run" /run
    # No systemd calls from a test
    ln -s /bin/true "$WORK/bin/systemctl"
    PATH="$WORK/bin:$PATH"
}

# new_case NAME SIZE FS: empty image, empty fstab, DISK not attached yet
new_case() {
    CASE=$1
    DIR="$WORK/$CASE"
    IMAGE="$DIR/disk.img"
    DISK="$DIR/disk"
    MOUNT="$DIR/data"
    FS=$3
    ERRORS=()
    mkdir "$DIR"
    truncate -s "$2" "$IMAGE"
    : > /etc/fstab
}

# Attaches the image. DISK is a link, which keeps the output readable.
attach() {
    LOOP=$(losetup --find --partscan --show "$IMAGE")
    LOOPS+=("$LOOP")
    ln -s "$LOOP" "$DISK"
}

partition() { sfdisk --quiet --label gpt "$DISK" && partprobe "$DISK"; }

attach_ext4_partition() {
    attach
    echo , | partition
    mkfs.ext4 -q "${LOOP}p1"
}

snapshot() { sync; cp --sparse=always "$IMAGE" "$DIR/before.img"; }

# Loads the script's functions without running it
load_script() {
    # shellcheck source=/dev/null
    source <(sed '/^main "\$@"$/d' "$SCRIPT")
}

# Runs the real data disk step and collects its output in OUT
run_step() {
    OUT=$(
        load_script
        # Read by the sourced script
        # shellcheck disable=SC2034
        WITH_DATA_DISK=1 DATA_DISK=$DISK DATA_FS=$FS DATA_MOUNT=$MOUNT BACKUP_DIR=$DIR/backup
        step_data_disk 2>&1
    )
    # Short paths keep a failure readable
    OUT=${OUT//"$DIR/"/}
}

says()     { grep -qF -- "$1" <<<"$OUT" || ERRORS+=("output lacks: $1"); }
says_not() { ! grep -qF -- "$1" <<<"$OUT" || ERRORS+=("output has: $1"); }
unchanged() { sync; cmp "$DIR/before.img" "$IMAGE" >/dev/null || ERRORS+=("image content changed"); }
mounted()  { [[ "$(findmnt -nro FSTYPE --mountpoint "$MOUNT")" == "$FS" ]] || ERRORS+=("$FS not mounted"); }
not_mounted() { ! mountpoint -q "$MOUNT" || ERRORS+=("mounted"); }

expect_abort() {
    snapshot
    run_step
    says "SAFETY ABORT"
    says "skipped disk"
    says_not "✓"
    unchanged
}

expect_refusal() {
    expect_abort
    not_mounted
    [[ ! -s /etc/fstab ]] || ERRORS+=("fstab changed")
}

finish_case() {
    if [[ ${#ERRORS[@]} -eq 0 ]]; then
        PASSED=$((PASSED + 1))
        echo "ok      $CASE"
        return
    fi
    FAILED=$((FAILED + 1))
    echo "FAILED  $CASE"
    printf '          %s\n' "${ERRORS[@]}"
    printf '          | %s\n' "${OUT//$'\n'/$'\n'          | }"
}

expect_format() {
    attach
    run_step
    says "formatted as $FS"
    says_not "✗"
    mounted
    grep -qF " $MOUNT " /etc/fstab || ERRORS+=("no fstab entry")
}

test_empty_disk_is_formatted_as_xfs() {
    new_case empty_disk_is_formatted_as_xfs 400M xfs
    expect_format
}

test_empty_disk_is_formatted_as_ext4() {
    new_case empty_disk_is_formatted_as_ext4 64M ext4
    expect_format
}

# expect_disk_name NAME: the disk is set up when given as NAME, and a second
# run finds it done
expect_disk_name() {
    DISK=$1
    run_step
    says "formatted as $FS"
    says_not "✗"
    mounted
    [[ "$(blkid -s LABEL -o value "${LOOP}p1")" == "data$(basename "$LOOP")" ]] || ERRORS+=("wrong label")
    snapshot
    run_step
    says "data already mounted"
    says_not "✗"
    says_not "✓"
    unchanged
}

test_kernel_name_ending_in_a_digit_is_formatted() {
    # Loop devices name their partitions like mmcblk0: loop0p1
    new_case kernel_name_ending_in_a_digit_is_formatted 400M xfs
    attach
    expect_disk_name "$LOOP"
}

test_by_id_name_is_formatted() {
    new_case by_id_name_is_formatted 400M xfs
    attach
    ln -s "$LOOP" "$DIR/ata-Example_Disk_1TB_0123456789"
    expect_disk_name "$DIR/ata-Example_Disk_1TB_0123456789"
}

test_nvme_by_id_name_is_formatted() {
    new_case nvme_by_id_name_is_formatted 400M xfs
    attach
    ln -s "$LOOP" "$DIR/nvme-Example_Disk_1TB_0123456789"
    expect_disk_name "$DIR/nvme-Example_Disk_1TB_0123456789"
}

test_first_partition_is_found_for_every_kind_of_disk() {
    # Loop devices cover only one naming scheme, so the others get a fake /sys
    new_case first_partition_is_found_for_every_kind_of_disk 1M ext4
    local disk suffix sys="$DIR/sys"
    for disk in sdz:1 mmcblk9:p1 nvme9n1:p1; do
        suffix=${disk#*:} disk=${disk%:*}
        mkdir -p "$sys/$disk/$disk$suffix" "$sys/$disk/${disk}${suffix%1}2" "$sys/$disk/queue"
        echo 1 > "$sys/$disk/$disk$suffix/partition"
        echo 2 > "$sys/$disk/${disk}${suffix%1}2/partition"
    done
    mount --bind "$sys" /sys/class/block
    OUT=$(load_script; for disk in sdz mmcblk9 nvme9n1; do first_partition "/dev/$disk"; done)
    umount /sys/class/block
    [[ "$OUT" == $'/dev/sdz1\n/dev/mmcblk9p1\n/dev/nvme9n1p1' ]] || ERRORS+=("wrong partitions")
}

test_filesystem_on_whole_disk_is_refused() {
    new_case filesystem_on_whole_disk_is_refused 64M ext4
    mkfs.ext4 -q "$IMAGE"
    attach
    expect_refusal
}

test_only_second_partition_is_refused() {
    new_case only_second_partition_is_refused 64M ext4
    attach
    printf '2: start=40M\n' | partition
    mkfs.ext4 -q "${LOOP}p2"
    expect_refusal
}

test_blank_first_partition_beside_data_is_refused() {
    new_case blank_first_partition_beside_data_is_refused 64M ext4
    attach
    printf ',30M\n,\n' | partition
    mkfs.ext4 -q "${LOOP}p2"
    expect_refusal
}

test_luks_is_refused() {
    new_case luks_is_refused 64M ext4
    echo secret | cryptsetup luksFormat --batch-mode --type luks2 \
        --pbkdf pbkdf2 --pbkdf-force-iterations 1000 "$IMAGE" -
    attach
    expect_refusal
}

test_lvm_is_refused() {
    new_case lvm_is_refused 64M ext4
    attach
    pvcreate --quiet --quiet --devices "$LOOP" "$LOOP"
    expect_refusal
}

test_lost_partition_table_is_refused() {
    new_case lost_partition_table_is_refused 64M ext4
    attach_ext4_partition
    wipefs --quiet --all --force "$LOOP"
    partx --delete "$LOOP"
    expect_refusal
}

test_lost_old_partition_table_is_refused() {
    new_case lost_old_partition_table_is_refused 64M ext4
    mkfs.ext4 -q -E offset=$((63 * 512)) "$IMAGE" 60M
    attach
    expect_refusal
}

test_data_disk_keeps_its_mount_point_when_names_swap() {
    new_case data_disk_keeps_its_mount_point_when_names_swap 400M xfs
    attach
    MOUNT="$DIR/data2"
    run_step
    cp /etc/fstab "$DIR/fstab"
    MOUNT="$DIR/data"
    run_step
    says "data2 already mounted"
    says_not "✗"
    says_not "✓"
    not_mounted
    cmp /etc/fstab "$DIR/fstab" || ERRORS+=("fstab changed")
}

test_stale_fstab_entry_of_mounted_disk_is_replaced() {
    new_case stale_fstab_entry_of_mounted_disk_is_replaced 400M xfs
    attach
    run_step
    cp /etc/fstab "$DIR/fstab"
    {
        sed 's/^/#/' "$DIR/fstab"
        echo "UUID=00000000-0000-0000-0000-000000000000 $MOUNT xfs defaults 0 2"
    } > /etc/fstab
    run_step
    says "fstab entry: "
    says_not "✗"
    cmp /etc/fstab "$DIR/fstab" || ERRORS+=("fstab entry not replaced")
}

test_fstab_without_final_newline_keeps_its_last_line() {
    new_case fstab_without_final_newline_keeps_its_last_line 400M xfs
    printf 'UUID=0000-0000 /boot/efi vfat umask=0077 0 1' > /etc/fstab
    attach
    run_step
    says_not "✗"
    mounted
    grep -qx 'UUID=0000-0000 /boot/efi vfat umask=0077 0 1' /etc/fstab || ERRORS+=("last line damaged")
}

test_fstab_entry_for_other_mount_point_is_refused() {
    new_case fstab_entry_for_other_mount_point_is_refused 64M ext4
    attach_ext4_partition
    echo "UUID=$(blkid -s UUID -o value "${LOOP}p1") /elsewhere ext4 defaults 0 2" > /etc/fstab
    expect_abort
    says "mounts it at /elsewhere"
    not_mounted
}

test_mounted_data_disk_is_already_done() {
    new_case mounted_data_disk_is_already_done 400M xfs
    attach
    run_step
    cp /etc/fstab "$DIR/fstab"
    snapshot
    run_step
    says "data already mounted"
    says_not "✗"
    says_not "✓"
    mounted
    unchanged
    cmp /etc/fstab "$DIR/fstab" || ERRORS+=("fstab changed")
}

test_disk_mounted_elsewhere_is_refused() {
    new_case disk_mounted_elsewhere_is_refused 64M ext4
    attach_ext4_partition
    mkdir "$DIR/elsewhere"
    mount -o ro "${LOOP}p1" "$DIR/elsewhere"
    expect_refusal
}

test_mount_point_of_another_disk_is_refused() {
    new_case mount_point_of_another_disk_is_refused 400M xfs
    attach
    mkdir "$MOUNT"
    mount -t tmpfs tmpfs "$MOUNT"
    expect_abort
    says "already in use by tmpfs"
}

test_failing_mkfs_is_reported() {
    # mkfs.xfs refuses anything below 300 MB
    new_case failing_mkfs_is_reported 100M xfs
    attach
    run_step
    says "skipped disk"
    says_not "formatted as"
    says_not "data mounted"
    not_mounted
    [[ ! -s /etc/fstab ]] || ERRORS+=("fstab changed")
}

test_failing_mount_is_reported() {
    new_case failing_mount_is_reported 64M ext4
    attach_ext4_partition
    echo "UUID=$(blkid -s UUID -o value "${LOOP}p1") $MOUNT ext4 no_such_option 0 2" > /etc/fstab
    snapshot
    run_step
    says "skipped disk"
    says_not "data mounted"
    not_mounted
    unchanged
}

isolate_host
for t in $(compgen -A function test_); do "$t"; finish_case; done
printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
[[ "$FAILED" -eq 0 ]]
