#!/usr/bin/bash
# Install Cloud Hypervisor (VMM), ch-remote, and the vhost-user helpers.
#
# Fedora does not package Cloud Hypervisor; Terra does. The Terra repo is
# defined for this dnf transaction only, so no third-party repo file is left
# in the image. The RPM sets cap_net_admin=ep on /usr/bin/cloud-hypervisor,
# which lets it create TAP interfaces without running as root.

set -eoux pipefail

if command -v dnf5 >/dev/null 2>&1; then
    pkgmgr="dnf5"
else
    pkgmgr="dnf"
fi

# shellcheck disable=SC2016 # $releasever is expanded by dnf, not the shell.
"${pkgmgr}" install -y \
    --nogpgcheck \
    --repofrompath='terra-wb,https://repos.fyralabs.com/terra$releasever' \
    cloud-hypervisor

command -v cloud-hypervisor ch-remote vhost_user_block vhost_user_net

rpm -q cloud-hypervisor
# The VMM cannot be executed in the build sandbox: the RPM gives it
# cap_net_admin=ep and the container runs with no_new_privs, so exec fails
# with EPERM. Verify the capability from the RPM database instead.
rpm -q --qf '[%{filecaps} %{filenames}\n]' cloud-hypervisor |
    grep -F 'cap_net_admin=ep /usr/bin/cloud-hypervisor'
ch-remote --version
