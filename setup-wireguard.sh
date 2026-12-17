#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export LC_ALL=C
D=/etc/wireguard
PORT=${PORT:-51820}; SUBNET=10.8.0.0/24; SERVER=10.8.0.1/24; CLIENT=10.8.0.2/32
fail(){ echo "ERROR: $*" >&2; exit 1; }
[[ $EUID == 0 ]] || fail 'Run with sudo bash.'
trap 'echo "Failed at line $LINENO. Existing keys are retained; rerun after resolving the error." >&2' ERR
exec 9>/run/lock/wireguard-setup.lock
flock -n 9 || fail 'Another setup is running.'
[[ $PORT =~ ^[0-9]{1,5}$ ]] && ((10#$PORT > 0 && 10#$PORT <= 65535)) || fail 'Invalid port'
PORT=$((10#$PORT))
WAN=${WAN:-$(ip -4 route show default | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1);exit}}')}
[[ $WAN =~ ^[a-zA-Z0-9_.:-]+$ && $WAN != wg0 ]] || fail 'Set WAN to your physical internet interface.'
ip link show "$WAN" >/dev/null
# Avoid modifying unrelated APT repositories. Use Ubuntu's own Noble sources only.
if ! command -v wg >/dev/null || ! command -v wg-quick >/dev/null || ! command -v iptables >/dev/null || ! command -v curl >/dev/null || ! command -v qrencode >/dev/null; then
  APT=(-o DPkg::Lock::Timeout=600 -o Acquire::Retries=2 -o Acquire::https::Timeout=20)
  if [[ -f /etc/apt/sources.list.d/ubuntu.sources ]]; then
    APT+=(-o Dir::Etc::sourcelist=/etc/apt/sources.list.d/ubuntu.sources -o Dir::Etc::sourceparts=-)
  fi
  echo 'Installing dependencies; waiting for automatic updates if necessary...'
  apt-get "${APT[@]}" update
  apt-get "${APT[@]}" install -y wireguard iptables curl qrencode
fi
install -d -m 700 "$D"
# Never replace an existing server configuration automatically.
if [[ -f $D/wg0.conf ]]; then
  echo 'Existing wg0.conf found; preserving it.'
  [[ -f $D/client1.conf ]] || fail 'Existing server has no client1.conf. Inspect existing peers before adding a client.'
  SP=$(awk -F ' *= *' '$1 ~ /^[[:space:]]*PrivateKey$/ {print $2;exit}' "$D/wg0.conf")
  CP=$(awk -F ' *= *' '$1 ~ /^[[:space:]]*PrivateKey$/ {print $2;exit}' "$D/client1.conf")
  SU=$(printf '%s\n' "$SP" | wg pubkey); CU=$(printf '%s\n' "$CP" | wg pubkey)
  grep -Fq "$CU" "$D/wg0.conf" || fail 'Client key does not match existing server peers.'
  grep -Fq "$SU" "$D/client1.conf" || fail 'Server key does not match client configuration.'
  PORT=$(awk -F ' *= *' '$1 ~ /^[[:space:]]*ListenPort$/ {print $2;exit}' "$D/wg0.conf")
  [[ $PORT =~ ^[0-9]+$ ]] || fail 'Existing configuration has no fixed ListenPort.'
else
  ip link show wg0 >/dev/null 2>&1 && fail 'wg0 exists without a configuration; inspect it manually.'
  [[ ! -e $D/client1.conf ]] || fail 'Orphaned client1.conf exists; preserve and inspect it before proceeding.'
  python3 - <<'PY'
import ipaddress as i, json, subprocess, sys
n=i.ip_network('10.8.0.0/24')
for r in json.loads(subprocess.check_output(['ip','-j','-4','route','show','table','all'])):
 d=r.get('dst','default')
 if d!='default' and i.ip_network(d,strict=False).overlaps(n): sys.exit('VPN subnet overlaps an existing route: '+d)
PY
  ENDPOINT=${ENDPOINT:-$(curl -4fsS --max-time 12 https://api.ipify.org || true)}
  [[ -n $ENDPOINT ]] || fail 'Public IP detection failed. Set ENDPOINT to your public IPv4 or DNS name.'
  [[ $ENDPOINT =~ ^[a-zA-Z0-9.-]+$ ]] || fail 'Invalid endpoint'
  keypair(){
    local name=$1 priv="$D/$1_private.key" pub="$D/$1_public.key" tmp derived
    if [[ -e $priv ]]; then
      chmod 600 "$priv"
      derived=$(wg pubkey < "$priv") || fail "Invalid private key: $priv. Back it up before replacing it."
      echo "Reusing $name private key." >&2
    else
      [[ ! -e $pub ]] || fail "Orphaned public key $pub; back it up first."
      tmp=$(mktemp "$D/.key.XXXXXX"); wg genkey > "$tmp"; mv "$tmp" "$priv"
      derived=$(wg pubkey < "$priv")
    fi
    if [[ -e $pub && $(cat "$pub") != "$derived" ]]; then
      cp -p "$pub" "$pub.backup.$(date +%s)"; echo "Backed up mismatched $pub" >&2
    fi
    printf '%s\n' "$derived" > "$pub"; chmod 600 "$pub"
  }
  keypair server; keypair client1
  SP=$(cat "$D/server_private.key"); SU=$(cat "$D/server_public.key")
  CP=$(cat "$D/client1_private.key"); CU=$(cat "$D/client1_public.key")
  [[ $SU != "$CU" ]] || fail 'Server and client keys must differ.'
  tmp=$(mktemp -d "$D/.setup.XXXXXX")
  trap 'rm -rf -- "$tmp"' EXIT
  cat > "$tmp/wg0.conf" <<CONF
[Interface]
Address = $SERVER
ListenPort = $PORT
PrivateKey = $SP
PostUp = iptables -w -t nat -A POSTROUTING -s $SUBNET -o $WAN -j MASQUERADE
PostDown = iptables -w -t nat -D POSTROUTING -s $SUBNET -o $WAN -j MASQUERADE
PostUp = iptables -w -I FORWARD -i %i -o $WAN -s $SUBNET -j ACCEPT
PostDown = iptables -w -D FORWARD -i %i -o $WAN -s $SUBNET -j ACCEPT
PostUp = iptables -w -I FORWARD -i $WAN -o %i -d $SUBNET -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
PostDown = iptables -w -D FORWARD -i $WAN -o %i -d $SUBNET -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
[Peer]
PublicKey = $CU
AllowedIPs = $CLIENT
CONF
  cat > "$tmp/client1.conf" <<CONF
[Interface]
PrivateKey = $CP
Address = $CLIENT
DNS = 1.1.1.1
[Peer]
PublicKey = $SU
Endpoint = $ENDPOINT:$PORT
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
CONF
  mv "$tmp/wg0.conf" "$D/wg0.conf"; mv "$tmp/client1.conf" "$D/client1.conf"
fi
chmod 600 "$D/wg0.conf" "$D/client1.conf"
printf 'net.ipv4.ip_forward = 1\n' > /etc/sysctl.d/90-wireguard-forward.conf
sysctl -p /etc/sysctl.d/90-wireguard-forward.conf
if command -v ufw >/dev/null && ufw status | grep -q '^Status: active'; then ufw allow "$PORT/udp"; fi
if ! systemctl is-active --quiet wg-quick@wg0; then
  ip link show wg0 >/dev/null 2>&1 && fail 'wg0 is managed outside systemd; inspect before starting.'
  systemctl start wg-quick@wg0 || { journalctl -u wg-quick@wg0 -n 25 --no-pager; fail 'WireGuard startup failed.'; }
fi
systemctl enable wg-quick@wg0
wg show wg0
printf '\nServer public key: %s\nClient public key: %s\nClient config: %s/client1.conf\n' "$SU" "$CU" "$D"
grep -E '^(Endpoint|Address) *=' "$D/client1.conf"
if [[ ${SHOW_SECRETS:-0} == 1 ]]; then
 printf 'Server private key: %s\nClient private key: %s\n' "$SP" "$CP"
 qrencode -t ANSIUTF8 < "$D/client1.conf"
fi
echo "Forward UDP $PORT on your router to this machine if needed. IPv4 only."
ip -4 addr show dev "$WAN"
