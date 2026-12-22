#!/bin/bash
# the dsm runs it as root on boot: a triggered task scheduler script with this file's content
set -eu

# surveillance station touches `/tmp/ss_liveview_watch.<ds>.<camera id>.<stream>` every 30s while it shows a camera's live view
# fakesynology-nixos streams a camera only while its marker, named by its mac address, is fresh
mkdir --parents /volume1/surveillance-import/.live

declare -A macs

while true; do
  for watch in /tmp/ss_liveview_watch.*[0-9]; do
    if [[ ! -e $watch ]]; then
      continue
    fi

    IFS=. read -r _ _ id _ <<<${watch##*/}

    # the web api leaves out the path of the camera's address, which is its mac address
    if [[ -z ${macs[$id]:-} ]]; then
      macs[$id]=$(sqlite3 -cmd '.timeout 10000' /var/packages/SurveillanceStation/target/system.db "select substr(path, 2) from camera where id = $id")
    fi

    marker=/volume1/surveillance-import/.live/${macs[$id]}
    if [[ -d /volume1/surveillance-import/${macs[$id]} && $watch -nt $marker ]]; then
      touch --reference=$watch $marker
    fi
  done

  sleep 1
done
