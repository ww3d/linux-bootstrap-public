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
# shellcheck source=tests/isolate.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../isolate.sh"

# A copy, because the original may be in a folder that is hidden from the test
SCRIPT="$WORK/bootstrap.sh"
cp -- "${1:-$REPO/bootstrap/debian-host/bootstrap.sh}" "$SCRIPT"
export BLKID_FILE="$WORK/blkid.tab"
LOOPS=()

cleanup() {
    local loop
    trap '' INT TERM
    # Lazy: the loop devices still hold the image files
    umount --recursive --lazy "$WORK" || true
    for loop in "${LOOPS[@]}"; do losetup --detach "$loop" || true; done
    rm -rf "$WORK"
}
trap cleanup EXIT
# One mount point above all test disks, for cleanup
mount --bind "$WORK" "$WORK"

# new_disk SIZE FS: empty image, empty fstab, DISK not attached yet
new_disk() {
    DIR="$WORK/$CASE"
    IMAGE="$DIR/disk.img"
    DISK="$DIR/disk"
    MOUNT="$DIR/data"
    FS=$2
    truncate -s "$1" "$IMAGE"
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

# Runs the real data disk step and collects its output in OUT
run_step() {
    run data_disk_step
    succeeds
    # Short paths keep a failure readable
    OUT=${OUT//"$DIR/"/}
}
data_disk_step() {
    load_script "$SCRIPT"
    # Read by the sourced script
    # shellcheck disable=SC2034
    WITH_DATA_DISK=1 DATA_DISK=$DISK DATA_FS=$FS DATA_MOUNT=$MOUNT BACKUP_DIR=$DIR/backup
    step_data_disk
}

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

expect_format() {
    attach
    run_step
    says "formatted as $FS"
    says_not "✗"
    mounted
    grep -qF " $MOUNT " /etc/fstab || ERRORS+=("no fstab entry")
}

test_empty_disk_is_formatted_as_xfs() {
    new_disk 400M xfs
    expect_format
}

test_empty_disk_is_formatted_as_ext4() {
    new_disk 64M ext4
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
    new_disk 400M xfs
    attach
    expect_disk_name "$LOOP"
}

test_by_id_name_is_formatted() {
    new_disk 400M xfs
    attach
    ln -s "$LOOP" "$DIR/ata-Example_Disk_1TB_0123456789"
    expect_disk_name "$DIR/ata-Example_Disk_1TB_0123456789"
}

test_nvme_by_id_name_is_formatted() {
    new_disk 400M xfs
    attach
    ln -s "$LOOP" "$DIR/nvme-Example_Disk_1TB_0123456789"
    expect_disk_name "$DIR/nvme-Example_Disk_1TB_0123456789"
}

test_first_partition_is_found_for_every_kind_of_disk() {
    # Loop devices cover only one naming scheme, so the others get a fake /sys
    new_disk 1M ext4
    local disk suffix sys="$DIR/sys"
    for disk in sdz:1 mmcblk9:p1 nvme9n1:p1; do
        suffix=${disk#*:} disk=${disk%:*}
        mkdir -p "$sys/$disk/$disk$suffix" "$sys/$disk/${disk}${suffix%1}2" "$sys/$disk/queue"
        echo 1 > "$sys/$disk/$disk$suffix/partition"
        echo 2 > "$sys/$disk/${disk}${suffix%1}2/partition"
    done
    mount --bind "$sys" /sys/class/block
    OUT=$(load_script "$SCRIPT"; for disk in sdz mmcblk9 nvme9n1; do first_partition "/dev/$disk"; done)
    umount /sys/class/block
    [[ "$OUT" == $'/dev/sdz1\n/dev/mmcblk9p1\n/dev/nvme9n1p1' ]] || ERRORS+=("wrong partitions")
}

test_system_disk_with_btrfs_subvolume_is_no_data_disk() {
    # Like the real ones: findmnt adds the subvolume unless told not to (-v),
    # and lsblk does not know a device of that name
    # shellcheck disable=SC2016
    stub findmnt '[[ "$1" == -*v* ]] && echo /dev/sda2 || echo "/dev/sda2[/@rootfs]"'
    # shellcheck disable=SC2016
    stub lsblk 'case "$*" in
        "-nd "*) printf "sda disk\nsdb disk\nsr0 rom\n" ;;
        *" /dev/sda2") printf "sda2 part\nsda disk\n" ;;
        *) exit 32 ;;
    esac'
    OUT=$(load_script "$SCRIPT"; get_data_disks)
    [[ "$OUT" == /dev/sdb ]] || ERRORS+=("wrong data disks")
}

test_emmc_boot_areas_are_left_out() {
    # The kernel lists the boot areas as disks of their own
    # shellcheck disable=SC2016
    stub lsblk '[[ "$1" != -*s* ]] || exit 0 # the system disk is none of them
        printf "%s disk\n" mmcblk0boot0 mmcblk0boot1 mmcblk0 sdb'
    run plan_disks
    succeeds
    [[ "$(grep ^PLAN <<<"$OUT")" == $'PLAN /dev/mmcblk0 /data\nPLAN /dev/sdb /data2' ]] || ERRORS+=("wrong plan")
}
# Only prints which disk would go where: a search must never reach real disks
plan_disks() {
    load_script "$SCRIPT"
    # Called by the sourced script
    # shellcheck disable=SC2317
    provision_disk() { echo "PLAN $1 $2"; }
    # shellcheck disable=SC2034
    WITH_DATA_DISK=1 DATA_DISK="" DATA_MOUNT=/data
    step_data_disk
}

test_filesystem_on_whole_disk_is_refused() {
    new_disk 64M ext4
    mkfs.ext4 -q "$IMAGE"
    attach
    expect_refusal
}

test_only_second_partition_is_refused() {
    new_disk 64M ext4
    attach
    printf '2: start=40M\n' | partition
    mkfs.ext4 -q "${LOOP}p2"
    expect_refusal
}

test_blank_first_partition_beside_data_is_refused() {
    new_disk 64M ext4
    attach
    printf ',30M\n,\n' | partition
    mkfs.ext4 -q "${LOOP}p2"
    expect_refusal
}

test_luks_is_refused() {
    new_disk 64M ext4
    echo secret | cryptsetup luksFormat --batch-mode --type luks2 \
        --pbkdf pbkdf2 --pbkdf-force-iterations 1000 "$IMAGE" -
    attach
    expect_refusal
}

test_lvm_is_refused() {
    new_disk 64M ext4
    attach
    pvcreate --quiet --quiet --devices "$LOOP" "$LOOP"
    expect_refusal
}

test_lost_partition_table_is_refused() {
    new_disk 64M ext4
    attach_ext4_partition
    wipefs --quiet --all --force "$LOOP"
    partx --delete "$LOOP"
    expect_refusal
}

test_lost_old_partition_table_is_refused() {
    new_disk 64M ext4
    mkfs.ext4 -q -E offset=$((63 * 512)) "$IMAGE" 60M
    attach
    expect_refusal
}

test_data_disk_keeps_its_mount_point_when_names_swap() {
    new_disk 400M xfs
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
    new_disk 400M xfs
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
    new_disk 400M xfs
    printf 'UUID=0000-0000 /boot/efi vfat umask=0077 0 1' > /etc/fstab
    attach
    run_step
    says_not "✗"
    mounted
    grep -qx 'UUID=0000-0000 /boot/efi vfat umask=0077 0 1' /etc/fstab || ERRORS+=("last line damaged")
}

test_fstab_entry_for_other_mount_point_is_refused() {
    new_disk 64M ext4
    attach_ext4_partition
    echo "UUID=$(blkid -s UUID -o value "${LOOP}p1") /elsewhere ext4 defaults 0 2" > /etc/fstab
    expect_abort
    says "mounts it at /elsewhere"
    not_mounted
}

test_mounted_data_disk_is_already_done() {
    new_disk 400M xfs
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
    new_disk 64M ext4
    attach_ext4_partition
    mkdir "$DIR/elsewhere"
    mount -o ro "${LOOP}p1" "$DIR/elsewhere"
    expect_refusal
}

test_mount_point_of_another_disk_is_refused() {
    new_disk 400M xfs
    attach
    mkdir "$MOUNT"
    mount -t tmpfs tmpfs "$MOUNT"
    expect_abort
    says "already in use by tmpfs"
}

test_failing_mkfs_is_reported() {
    # mkfs.xfs refuses anything below 300 MB
    new_disk 100M xfs
    attach
    run_step
    says "skipped disk"
    says_not "formatted as"
    says_not "data mounted"
    not_mounted
    [[ ! -s /etc/fstab ]] || ERRORS+=("fstab changed")
}

test_failing_mount_is_reported() {
    new_disk 64M ext4
    attach_ext4_partition
    echo "UUID=$(blkid -s UUID -o value "${LOOP}p1") $MOUNT ext4 no_such_option 0 2" > /etc/fstab
    snapshot
    run_step
    says "skipped disk"
    says_not "data mounted"
    not_mounted
    unchanged
}

run_tests
