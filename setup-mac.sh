#!/usr/bin/env bash
set -e
MAGIC="BANANA-HANDSHAKE-v1"
PORT=50000
BROADCAST="169.254.255.255"
SHARE_NAME="biglink"
OS_TAG="darwin"
[[ "$OSTYPE" != "darwin"* ]] && OS_TAG="linux"

HOSTNAME_LOCAL=$(hostname -s)
PAYLOAD="$MAGIC::$OS_TAG::$HOSTNAME_LOCAL::$SHARE_NAME"

echo "[*] Ensuring interface is on auto/DHCP..."
if [[ "$OS_TAG" == "darwin" ]]; then
    SVC=$(networksetup -listallnetworkservices | grep -i ethernet | head -1)
    [[ -n "$SVC" ]] && networksetup -setdhcp "$SVC" 2>/dev/null || true
fi

echo "[*] Waiting for link-local address..."
MY_IP=""
for i in $(seq 1 30); do
    MY_IP=$(ifconfig 2>/dev/null | grep -oE '169\.254\.[0-9]+\.[0-9]+' | head -1)
    [[ -n "$MY_IP" ]] && break
    sleep 2
done
[[ -z "$MY_IP" ]] && { echo "[!] No link-local IP after 60s. Check cable."; exit 1; }
echo "[+] My IP: $MY_IP"

echo "[*] Broadcasting as: $PAYLOAD"
nc -ul $PORT > /tmp/handshake_recv &
LISTEN_PID=$!

PEER_IP=""; PEER_OS=""; PEER_HOST=""
START=$(date +%s)
while [[ $(( $(date +%s) - START )) -lt 120 ]]; do
    echo -n "$PAYLOAD" | nc -u -w1 "$BROADCAST" "$PORT" 2>/dev/null || true
    if [[ -s /tmp/handshake_recv ]]; then
        LINE=$(cat /tmp/handshake_recv)
        if [[ "$LINE" == "$MAGIC"* ]] && [[ "$LINE" != "$PAYLOAD" ]]; then
            IFS='::' read -r _ PEER_OS PEER_HOST PEER_SHARE <<< "$LINE"
            PEER_IP=$(arp -a | grep -oE '169\.254\.[0-9]+\.[0-9]+' | grep -v "$MY_IP" | head -1)
            [[ -n "$PEER_IP" ]] && break
        fi
    fi
    sleep 1
done
kill "$LISTEN_PID" 2>/dev/null
rm -f /tmp/handshake_recv

[[ -z "$PEER_IP" ]] && { echo "[!] No peer found. Check: arp -a"; exit 1; }
echo "[+] Peer found: $PEER_HOST ($PEER_OS) @ $PEER_IP"

if [[ "$OS_TAG" == "darwin" ]]; then
    echo "[*] Enabling SMB share '$SHARE_NAME' on \$HOME..."
    sudo sharing -a "$HOME" -S "$SHARE_NAME" -s 001 2>/dev/null || \
        echo "[!] Add manually: System Settings > Sharing > File Sharing > +"
fi

echo "[*] Mounting peer's share '$SHARE_NAME'..."
read -p "Username on $PEER_HOST: " REMOTE_USER
MOUNT_POINT="/Volumes/$SHARE_NAME"
[[ "$OS_TAG" == "linux" ]] && MOUNT_POINT="/mnt/$SHARE_NAME" && sudo mkdir -p "$MOUNT_POINT"

if [[ "$OS_TAG" == "darwin" ]]; then
    mkdir -p "$MOUNT_POINT"
    mount_smbfs "//$REMOTE_USER@$PEER_IP/$SHARE_NAME" "$MOUNT_POINT"
else
    read -s -p "Password: " REMOTE_PASS; echo
    sudo mount -t cifs "//$PEER_IP/$SHARE_NAME" "$MOUNT_POINT" -o "username=$REMOTE_USER,password=$REMOTE_PASS"
fi
echo "[+] Done. Mounted at $MOUNT_POINT"
