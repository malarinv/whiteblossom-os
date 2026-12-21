#!/bin/bash

# Rebuild accountsservice with systemd-homed user creation enabled.
#
# Fedora builds accountsservice with -Dcreate_homed=false, so GUI firstboot
# (GNOME Initial Setup) creates regular users. With the option enabled
# accounts-daemon creates systemd-homed users (encrypted home) and falls back
# to useradd only when homed is unavailable.
#
# The exact Fedora source RPM installed in the base image is rebuilt, so the
# daemon matches the base's glib/systemd ABI. Only the daemon is copied to
# /out; all build dependencies stay in this builder stage.

set -euxo pipefail

export HOME=/tmp
cd /tmp

dnf5 install -y rpm-build redhat-rpm-config meson ninja-build gcc dnf5-plugins patch

# Rebuild the exact accountsservice version installed in the base image (the
# source package can be newer than the base; the updates archive keeps old
# releases). A version mismatch means a daemon newer than its libraries.
version=$(rpm -q --qf '%{VERSION}-%{RELEASE}' accountsservice)
repos="--enablerepo=fedora-source"
# The archive keeps superseded releases; it is not configured everywhere.
if dnf5 repolist --all 2>/dev/null | grep -q 'fedora-updates-archive-source'; then
    repos="$repos --enablerepo=fedora-updates-archive-source"
fi
dnf5 download --source $repos "accountsservice-${version}"
rpm --define "_topdir /tmp/rpmbuild" -i accountsservice-*.src.rpm
dnf5 builddep -y /tmp/rpmbuild/SPECS/accountsservice.spec
rpmbuild --define "_topdir /tmp/rpmbuild" -bp /tmp/rpmbuild/SPECS/accountsservice.spec --nodeps

cd /tmp/rpmbuild/BUILD/accountsservice-*-build/accountsservice-*

# user_prepare_blobs() hands its g_autoptr GError to
# g_propagate_prefixed_error() (which takes ownership) and then frees it again,
# so the caller reads a freed GError and crashes in g_set_error() when the blob
# directory cannot be opened - this hangs GNOME Initial Setup.
script_dir=$(dirname "$(readlink -f "$0")")
patch -p1 -i "$script_dir/patches/accountsservice-blob-error-double-free.patch"

# Mirror the options Fedora's %meson macro passes (localstatedir especially:
# the daemon otherwise looks in /var/local/lib/AccountsService), plus homed.
meson setup build -Dcreate_homed=true -Dlocalstatedir=/var -Dadmin_group=wheel
meson compile -C build

mkdir -p /out
cp build/src/accounts-daemon /out/
