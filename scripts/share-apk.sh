#!/usr/bin/env bash
# Publish a signed build for 15 minutes, independent of the calling chat turn.
set -euo pipefail
cd "$(dirname "$0")/.."
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
bt=${BT:-${ANDROID_HOME:-$HOME/Android/Sdk}/build-tools/35.0.0}
ip=$(tailscale ip -4)
[[ $ip =~ ^100\.([0-9]+)\.[0-9]+\.[0-9]+$ ]] && (( BASH_REMATCH[1] >= 64 && BASH_REMATCH[1] <= 127 )) || {
    echo 'No Tailscale IPv4 address' >&2; exit 1
}
port=$((20000 + RANDOM))
token=$(openssl rand -hex 16)
unit=codebender-apk-${token:0:8}
dir=$XDG_RUNTIME_DIR/$unit
umask 077
mkdir "$dir"
trap 'rm -rf -- "$dir"' EXIT
mkdir -p "$dir/www/$token"
apk=$dir/www/$token/Codebender.apk
cp mobile/Codebender.apk "$apk"
"$bt/apksigner" verify "$apk"
printf '.apk:application/vnd.android.package-archive\n' > "$dir/httpd.conf"
systemd-run --user --quiet --collect --unit="$unit" --service-type=exec \
    -p RuntimeMaxSec=15min -p RuntimeDirectory="$unit" -p RuntimeDirectoryMode=0700 \
    "$(command -v busybox)" httpd -f -c "$dir/httpd.conf" -h "$dir/www" -p "$ip:$port"
# systemd now owns cleanup, including on early stop.
trap - EXIT
url=http://$ip:$port/$token/Codebender.apk
if ! curl --noproxy '*' -fsS --max-time 5 "$url" | cmp -s - "$apk"; then
    systemctl --user stop "$unit" || true
    exit 1
fi
echo "$url"
echo "Expires in 15 minutes. Stop early: systemctl --user stop $unit"