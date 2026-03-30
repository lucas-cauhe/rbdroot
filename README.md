# RBD image as rootfs

## Usage

### Create a rootfs and import it in ceph

You can use tools like `debootstrap` or `docker export` to create or export
rootfs which is all that is needed from the rbd image.

Create a new user in ceph, which has capabilities for the pool where the rbd
image is going to be located.

Then you will need to specify the connection parameters in the `grub.cfg`
file, either in `/boot/grub` if physically installed or `assets/grub.cfg` if
virtual

> [!WARNING]  
> Make sure that the rootfs you are using has the same kernel version as the one
> you are running `install.sh` on, otherwise there might be kernel modules
> compatibility conflicts.

### Build the kernel and initrd images

`./install.sh -m <modules_file>`

### Create and install grub image

First you will have to configure the `example-grub.cfg` file located in the `assets`
directory and rename it to `grub.cfg`.

`./install.sh -g -m <modules_file>`

### Modules file format

This file contains a list of kernel modules specified one by line.

See `example-modules`.

## Testing

Use the `rbdroot` script to run a QEMU virtual machine either with a grub image
or separate kernel and initrd images with kernel parameters.

With grub image

`./rbdroot -g grub.img`

With separate kernel, initrd and kernel parameters

`./rbdroot -k vmlinuz-<kernel_version> -i initrd.img-<kernel_version> -p 
"console=ttyS0 root=/dev/rbd ro boot=rbd rootfstype=<fstype> ip=<static_ip_config> rbdroot=<rbd_connection>"`

**Credits to Paul Emmerich for uploading this [patch](https://lists.debian.org/debian-kernel/2015/06/msg00161.html)**
