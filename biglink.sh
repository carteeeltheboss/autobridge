#===BASH-START===
set -e
MAGIC="BANANA-HANDSHAKE-v1"
PORT=50000
BROADCAST="169.254.255.255"
SHARE_NAME="biglink"
OS_TAG="darwin"
[[ "$OSTYPE" != "darwin"* ]] && OS_TAG="linux"
HOSTNAME_LOCAL=$(hostname -s)

MOUNT_POINT="/Volumes/$SHARE_NAME"
[[ "$OS_TAG" == "linux" ]] && MOUNT_POINT="/mnt/$SHARE_NAME"

cleanup() {
    echo "[*] Cleaning up any previous biglink setup..."

    # unmount if mounted (ignore errors if not mounted)
    if mount | grep -q "$MOUNT_POINT"; then
        echo "[*] Unmounting $MOUNT_POINT..."
        umount "$MOUNT_POINT" 2>/dev/null || diskutil unmount "$MOUNT_POINT" 2>/dev/null || true
    fi

    # remove the share we created (macOS only)
    if [[ "$OS_TAG" == "darwin" ]]; then
        if sharing -l 2>/dev/null | grep -q "$SHARE_NAME"; then
            echo "[*] Removing SMB share '$SHARE_NAME'..."
            sudo sharing -r "$SHARE_NAME" 2>/dev/null || true
        fi
    fi

    # kill any stray listener from a previous crashed run
    pkill -f "nc -ul $PORT" 2>/dev/null || true
    rm -f /tmp/handshake_recv

    echo "[+] Cleanup done."
}

start_connection() {
    cleanup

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
    [[ "$OS_TAG" == "linux" ]] && sudo mkdir -p "$MOUNT_POINT"

    if [[ "$OS_TAG" == "darwin" ]]; then
        mkdir -p "$MOUNT_POINT"
        mount_smbfs "//$REMOTE_USER@$PEER_IP/$SHARE_NAME" "$MOUNT_POINT"
    else
        read -s -p "Password: " REMOTE_PASS; echo
        sudo mount -t cifs "//$PEER_IP/$SHARE_NAME" "$MOUNT_POINT" -o "username=$REMOTE_USER,password=$REMOTE_PASS"
    fi
    echo "[+] Done. Mounted at $MOUNT_POINT"
}

echo "=== biglink setup ==="
echo "1) Establish connection"
echo "2) Destroy / cleanup previous setup"
read -p "Choose [1/2]: " CHOICE

case "$CHOICE" in
    1) start_connection ;;
    2) cleanup ;;
    *) echo "[!] Invalid choice."; exit 1 ;;
esac
#===BASH-END===

#===PWSH-START===
$MAGIC = "BANANA-HANDSHAKE-v1"
$PORT = 50000
$BROADCAST = [System.Net.IPAddress]::Parse("169.254.255.255")
$SHARE_NAME = "biglink"
$OS_TAG = "windows"
$HOSTNAME_LOCAL = $env:COMPUTERNAME
$DRIVE_LETTER = "Z:"

function Cleanup {
    Write-Host "[*] Cleaning up any previous biglink setup..."

    # remove mapped drive if present
    if (Get-PSDrive -Name ($DRIVE_LETTER.TrimEnd(":")) -ErrorAction SilentlyContinue) {
        net use $DRIVE_LETTER /delete /y 2>$null | Out-Null
    } else {
        net use $DRIVE_LETTER /delete /y 2>$null | Out-Null
    }

    # remove the share we created
    if (Get-SmbShare -Name $SHARE_NAME -ErrorAction SilentlyContinue) {
        Write-Host "[*] Removing SMB share '$SHARE_NAME'..."
        Remove-SmbShare -Name $SHARE_NAME -Force -Confirm:$false -ErrorAction SilentlyContinue
    }

    # restore SMB signing/encryption defaults
    Set-SmbServerConfiguration -RequireSecuritySignature $true -EncryptData $true -Force -ErrorAction SilentlyContinue

    Write-Host "[+] Cleanup done."
}

function Start-Connection {
    Cleanup

    $PAYLOAD = "$MAGIC" + "::" + "$OS_TAG" + "::" + "$HOSTNAME_LOCAL" + "::" + "$SHARE_NAME"

    Write-Host "[*] Ensuring interface is on auto/DHCP..."
    $iface = Get-NetAdapter | Where-Object {$_.Status -eq "Up"} | Select-Object -First 1
    if (-not $iface) { Write-Host "[!] No active adapter found."; return }
    Set-NetIPInterface -InterfaceAlias $iface.Name -Dhcp Enabled -ErrorAction SilentlyContinue

    Write-Host "[*] Waiting for link-local address..."
    $myIP = $null
    for ($i=0; $i -lt 30; $i++) {
        $myIP = (Get-NetIPAddress -InterfaceAlias $iface.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                 Where-Object {$_.IPAddress -like "169.254.*"}).IPAddress
        if ($myIP) { break }
        Start-Sleep -Seconds 2
    }
    if (-not $myIP) { Write-Host "[!] No link-local IP after 60s."; return }
    Write-Host "[+] My IP: $myIP"

    Write-Host "[*] Broadcasting as: $PAYLOAD"
    $udp = New-Object System.Net.Sockets.UdpClient
    $udp.EnableBroadcast = $true
    $udp.Client.SetSocketOption([System.Net.Sockets.SocketOptionLevel]::Socket, [System.Net.Sockets.SocketOptionName]::ReuseAddress, $true)
    $udp.Client.Bind((New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, $PORT)))
    $udp.Client.ReceiveTimeout = 1000
    $bytes = [System.Text.Encoding]::ASCII.GetBytes($PAYLOAD)
    $remoteEP = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)

    $peerIP = $null; $peerOS = $null; $peerHost = $null
    $deadline = (Get-Date).AddSeconds(120)
    while ((Get-Date) -lt $deadline -and -not $peerIP) {
        $udp.Send($bytes, $bytes.Length, (New-Object System.Net.IPEndPoint($BROADCAST, $PORT))) | Out-Null
        try {
            $received = $udp.Receive([ref]$remoteEP)
            $msg = [System.Text.Encoding]::ASCII.GetString($received)
            if ($msg.StartsWith($MAGIC) -and $msg -ne $PAYLOAD) {
                $parts = $msg -split "::"
                $peerOS = $parts[1]; $peerHost = $parts[2]
                $peerIP = $remoteEP.Address.ToString()
            }
        } catch {}
        Start-Sleep -Milliseconds 500
    }
    $udp.Close()
    if (-not $peerIP) { Write-Host "[!] No peer found after 120s."; return }
    Write-Host "[+] Peer found: $peerHost ($peerOS) @ $peerIP"

    Write-Host "[*] Creating local SMB share '$SHARE_NAME' on C:\..."
    New-SmbShare -Name $SHARE_NAME -Path "C:\" -FullAccess "Everyone" -ErrorAction SilentlyContinue | Out-Null
    Set-SmbServerConfiguration -RequireSecuritySignature $false -EncryptData $false -Force

    Write-Host "[*] Mounting peer's share '$SHARE_NAME'..."
    $remoteUser = Read-Host "Username on $peerHost"
    net use $DRIVE_LETTER "\\$peerIP\$SHARE_NAME" /user:$remoteUser /persistent:yes
    Write-Host "[+] Done. Mapped as $DRIVE_LETTER"
}

Write-Host "=== biglink setup ==="
Write-Host "1) Establish connection"
Write-Host "2) Destroy / cleanup previous setup"
$choice = Read-Host "Choose [1/2]"

switch ($choice) {
    "1" { Start-Connection }
    "2" { Cleanup }
    default { Write-Host "[!] Invalid choice." }
}
#===PWSH-END===
