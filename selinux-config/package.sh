#!/usr/bin/env bash
# Copyright IBM Corp. 2020, 2023
# SPDX-License-Identifier: MPL-2.0

set -xeu pipefail

if [ "$(id -u)" != "0" ]; then
  echo "You must be root to run this script"
  exit 1
fi

HC_VERSION=${HC_VERSION:-0.0.1}

echo "Installing SELinux build dependencies (RHEL)"
yum -y install policycoreutils-devel setools-console rpm-build \
               selinux-policy-devel selinux-policy-targeted

echo "Updating #VERSION# in vault.te"
sed -i "s^#VERSION#^${HC_VERSION}^g" policies/vault.te

# Run the sepolicy builder
sh ./vault.sh
