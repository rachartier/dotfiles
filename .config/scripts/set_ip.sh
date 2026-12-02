#!/bin/bash
set -euo pipefail

iface=eth0
# One "name ip" line per preset, split by spaces; Rex's ip_popup reads the same file.
# The name labels the preset's whole /24 subnet. The file stays out of the
# dotfiles, so it may be missing: then there are no presets.
presets_file="$(dirname "$0")/ip-presets.tsv"
[[ -f $presets_file ]] || presets_file=/dev/null

name_of() {
    awk -F' +' -v net="${1%.*}" '{ sub(/\.[0-9]+$/, "", $2) } $2 == net { print $1; exit }' \
        "$presets_file"
}

# An IP argument (from Rex's picker) skips fzf.
if [[ $# -gt 0 ]]; then
    ip=$1
else
    out=$(awk -F' +' '{ printf "%-10s %s\n", $1, $2 }' "$presets_file" |
        "$HOME/.fzf/bin/fzf" --print-query --prompt "IP> " || true)

    query=$(sed -n 1p <<<"$out")
    choice=$(sed -n 2p <<<"$out" | awk '{print $NF}')

    # A fully typed IP wins over the highlighted preset.
    if [[ $query =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        ip=$query
    else
        ip=$choice
    fi
fi

[[ -n $ip ]] || {
    echo "No IP selected" >&2
    exit 1
}

IFS=. read -ra o <<<"$ip"
for n in "${o[@]}"; do
    ((n <= 255)) || {
        echo "Invalid IP: $ip" >&2
        exit 1
    }
done

gw="${o[0]}.${o[1]}.${o[2]}.1"

sudo ip addr flush dev "$iface"
sudo ip addr add "$ip/24" dev "$iface"
sudo ip link set "$iface" up
sudo ip route add default via "$gw" dev "$iface"

name=$(name_of "$ip")
echo "$iface -> $ip/24 via $gw${name:+ ($name)}"
