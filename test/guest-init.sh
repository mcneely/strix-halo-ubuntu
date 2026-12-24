#cloud-config
# Fetched by cloud-init inside the disposable test VM.
# @REPO_URL@ is substituted by test/vm.sh (http://10.0.2.2:<port>).

package_update: true
packages:
  - bash
  - make
  - sudo
  - curl
  - ca-certificates
  - git
  - python3
  - tar
  - cloud-guest-utils
  - e2fsprogs
write_files:
  - path: /root/strix-fetch.sh
    permissions: "0755"
    content: |
      #!/bin/bash
      set -u
      if [ -c /dev/ttyS0 ]; then
        exec > >(tee -a /var/log/strix-guest.log /dev/ttyS0) 2>&1
      fi
      url="@REPO_URL@/repo.tar"
      echo "=== guest: fetching $url ==="
      mkdir -p /srv
      if ! curl -fL --retry 5 --retry-delay 2 -o /tmp/repo.tar "$url"; then
        echo "GUEST-RESULT: FAIL (repo download)"
        sync
        sleep 2
        poweroff -f
        exit 1
      fi
      if ! tar -C /srv -xf /tmp/repo.tar; then
        echo "GUEST-RESULT: FAIL (repo extract)"
        sync
        sleep 2
        poweroff -f
        exit 1
      fi
      if [ ! -f /srv/test/guest-run.sh ]; then
        echo "GUEST-RESULT: FAIL (payload missing guest-run.sh)"
        sync
        sleep 2
        poweroff -f
        exit 1
      fi
      src=$(findmnt -n -o SOURCE / || true)
      disk=$(lsblk -no PKNAME "$src" 2>/dev/null || true)
      part=$(lsblk -no PARTN "$src" 2>/dev/null || true)
      if [ -n "${disk:-}" ] && [ -n "${part:-}" ]; then
        growpart "/dev/$disk" "$part" || true
        resize2fs "$src" || true
      fi
      df -h / || true
      export STRIX_GUEST=1
      exec bash /srv/test/guest-run.sh
runcmd:
  - [bash, /root/strix-fetch.sh]
