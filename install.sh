#!/usr/bin/env bash

#
# Create and install kernel and initrd images in the grub bootloader and mount
# a RBD image as rootfs.
#

ASSETS=./assets
RESULTS=./results
INITRD="$ASSETS/custom-initrd.img"
OUT_INITRD="$RESULTS/custom-initrd.img"
TMP_DEF="/tmp/initrd"
BOOT_LABEL="boot"
KVERSION="$(uname -r)"
KERNEL_IMAGE="/boot/vmlinuz-$KVERSION"

[ ! -e $RESULTS ] && mkdir $RESULTS

#
# Check that all important packages are installed
#
prereqs () {
    # Check initramfs-tools package is installed
    dpkg-query -W initramfs-tools &>/dev/null || \
        $(echo "package initramfs-tools is not installed" && \
        exit 1)
}

#
# Read modules file and load the modules into the new initrd image
#
load_modules () {

   # Create new initrd
   echo -n "Creating new initramfs with version $KVERSION..."
   sudo update-initramfs -c -k $KVERSION -b ./
   echo "done"

   echo -n "Updating new initramfs..."
   CURRENT_INITRD="initrd.img-$KVERSION"
   sudo cp /boot/$CURRENT_INITRD /boot/initrd.img.back
   sudo mv $CURRENT_INITRD /boot

   # Write modules to /etc/initramfs/modules file
   sudo bash -c "cat $MODULES_FILE >> /etc/initramfs-tools/modules"

   # Update custom initramfs image
   sudo update-initramfs -u -k $KVERSION
   echo "done"
   sudo mv /boot/$CURRENT_INITRD $INITRD
   sudo mv /boot/initrd.img.back /boot/$CURRENT_INITRD
}

#
# Patch the new initrd image with rbd rootfs capabilities
#
apply_initrd_changes () {

    mkdir $TMP_DEF
    echo -n "Extracting $INITRD initrd image into $TMP_DEF..."
    unmkinitramfs $INITRD $TMP_DEF
    echo "done"

    [ ! -e "$TMP_DEF/early" ] && \
        TARGET_DIR=$TMP_DEF || \
        TARGET_DIR="$TMP_DEF/main"

    #
    # Apply changes to new initrd
    #

    # Copy new rbd scripts
    echo -n "Copying assets to new image..."
    cp -r $ASSETS/rbd* $TARGET_DIR/scripts
    find $TARGET_DIR/scripts/rbd* -type f | grep -v 'ORDER$' | xargs chmod +x
    echo "done"


    echo "Building new initrd image..."
    # Build initrd image
    cd $TARGET_DIR && find . | \
        cpio -H newc -o 2>/dev/null | gzip > $TMP_DEF/main.cpio.gz
    cd - &>/dev/null
    if [ -e "$TMP_DEF/early" ]; then
        EARLY_DIR="$TMP_DEF/early.cpio"
        cd $TMP_DEF/early && find . | \
            cpio -H newc -o --file $EARLY_DIR 2>/dev/null
        cd -
    fi
    cat $EARLY_DIR $TMP_DEF/main.cpio.gz > $OUT_INITRD
    echo "done"

    rm -rf $TMP_DEF

}

#
# Partition a raw image and install a bootable partition on it
#
grub_partition () {
    PARTITION_IMG="sudo parted $1"

    $PARTITION_IMG mktable msdos

    $PARTITION_IMG mkpart primary ext4 1MiB 100%

    $PARTITION_IMG set 1 boot on
}

#
# Create the grub environment in a block device image
#
setup_img () {

    DEVICE=$(sudo losetup -Pf --show $1)
    PARTITION="${DEVICE}p1"

    sudo mkfs.ext4 $PARTITION

    sudo mount $PARTITION $2

    sudo mkdir -p $2/grub
}


#
# Clean the installation of a grub image
#
clean_install () {

    sync

    sudo umount $1

    sudo losetup -d $2
}

#
# Install grub, copy kernel and initrd images, and label the device for /boot
# mount
#
build_grub_image () {
    echo "Creating grub image"

    GRUB_SIZE=$(ls -lh $KERNEL_IMAGE $OUT_INITRD |\
        awk '{sum  += $5} END {printf "%.0f", (log(sum)/log(2))}')
    GRUB_SIZE=$((2**($GRUB_SIZE+1)))
    echo "grub image size will be $GRUB_SIZE MB"
    GRUB_IMG="$RESULTS/rbdroot-grub.img"
    MOUNTPOINT="/mnt"
    dd if=/dev/zero of=$GRUB_IMG bs=1M count=$GRUB_SIZE &>/dev/null

    echo -n "Partitioning empty image..."
    grub_partition $GRUB_IMG &>/dev/null
    echo "done"

    echo -n "Installing FS on image..."
    setup_img $GRUB_IMG $MOUNTPOINT &>/dev/null
    echo "done"

    echo -n "Installing grub, kernel and initrd..."
    sudo grub-install --boot-directory=$MOUNTPOINT $DEVICE &>/dev/null
    [ $? -ne 0 ] && \
        echo "Error found installing grub, please run the following command to debug:\n \
        sudo grub-install --boot-directory=$MOUNTPOINT $DEVICE" &&
        exit 1

    sudo cp $KERNEL_IMAGE $OUT_INITRD $MOUNTPOINT
    sudo cp $GRUB_CONFIG $MOUNTPOINT/grub


    sudo e2label $PARTITION $BOOT_LABEL
    echo "done"

    clean_install $MOUNTPOINT $DEVICE
}

#
# CL arguments parsing
#
while [ $# -gt 0 ]; do
    case $1 in
        -g)
            CREATE_GRUB="yes"
            GRUB_CONFIG="$ASSETS/grub.cfg"
            shift
            ;;
        -m)
            MODULES_FILE=$2
            shift 2
            ;;
        *)
            echo "unrecognized parameter $param"
            exit 1
            ;;
    esac
done

#
# Main script
#

prereqs

load_modules

apply_initrd_changes

[ "$CREATE_GRUB" = "yes" ] && build_grub_image
