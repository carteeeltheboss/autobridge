$MAGIC = "BANANA-HANDSHAKE-v1"
$PORT = 50000
$BROADCAST = [System.Net.IPAddress]::Parse("169.254.255.255")
$SHARE_NAME = "biglink"
$OS_TAG = "windows"
$HOSTNAME_LOCAL = $env:COMPUTERNAME
$PAYLOAD = "$MAGIC" + "::" + "$OS_TAG" + "::" + "$HOSTNAME_LOCAL" + "::" + "$SHARE_NAME"

Write-Host "[*] Ensuring interface is on auto/DHCP..."
$iface = Get-NetAdapter | Where-Object {$_.Status -eq "Up"} | Select-Object -First 1
Set-NetIPInterface -InterfaceAlias $iface.Name -Dhcp Enabled -ErrorAction SilentlyContinue

Write-Host "[*] Waiting for link-local address..."
$myIP = $null
for ($i=0; $i -lt 30; $i++) {
    $myIP = (Get-NetIPAddress -InterfaceAlias $iface.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue |
             Where-Object {$_.IPAddress -like "169.254.*"}).IPAddress
    if ($myIP) { break }
    Start-Sleep -Seconds 2
}
if (-not $myIP) { Write-Host "[!] No link-local IP after 60s."; exit 1 }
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
if (-not $peerIP) { Write-Host "[!] No peer found after 120s."; exit 1 }
Write-Host "[+] Peer found: $peerHost ($peerOS) @ $peerIP"

Write-Host "[*] Creating local SMB share '$SHARE_NAME' on C:\..."
if (-not (Get-SmbShare -Name $SHARE_NAME -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name $SHARE_NAME -Path "C:\" -FullAccess "Everyone" | Out-Null
    Set-SmbServerConfiguration -RequireSecuritySignature $false -EncryptData $false -Force
}

Write-Host "[*] Mounting peer's share '$SHARE_NAME'..."
$remoteUser = Read-Host "Username on $peerHost"
net use Z: "\\$peerIP\$SHARE_NAME" /user:$remoteUser /persistent:yes
Write-Host "[+] Done. Mapped as Z:"
