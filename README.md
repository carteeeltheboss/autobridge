BIGLINK - USAGE INSTRUCTIONS
=============================

Contents of this zip:
- setup-mac.sh    -> macOS / Linux only, standalone
- setup-win.ps1   -> Windows only, standalone
- biglink.sh      -> polyglot, single file containing both versions
- commands.txt    -> this file

General flow:
1. Connect both machines via RJ45 (or direct link of your choice)
2. Run the matching script on BOTH machines AT THE SAME TIME
3. Each script asks you a menu:
     1) Establish connection
     2) Destroy / cleanup previous setup
4. Choosing "1" auto-cleans any leftover state from a previous run first
   (unmounts, removes old share, restores SMB signing defaults), THEN
   discovers the peer and sets up sharing. This means it's safe to just
   always pick "1" even if you're not sure what state things are in -
   it won't stack broken configs on top of each other.
5. Choosing "2" only cleans up and exits - use this when you're done for
   the session and want to fully revert the changes.
6. You will be prompted once for username (and password on Linux/Windows)
   for the mount step - this cannot be automated safely.

IMPORTANT: always run option 2 (destroy) on both machines when you're
done, especially on Windows - the C:\ share stays exposed to ANY device
that can reach the machine (not just your direct link) until removed.


=====================================
OPTION 1: STANDALONE SCRIPTS (recommended, simplest)
=====================================

--- On macOS or Linux, run: ---

    chmod +x setup-mac.sh
    ./setup-mac.sh

    or directly from a hosted URL:
    curl -sSL <your-hosted-url>/setup-mac.sh | bash


--- On Windows, run (PowerShell): ---

    powershell -ExecutionPolicy Bypass -File setup-win.ps1

    or directly from a hosted URL:
    irm <your-hosted-url>/setup-win.ps1 | iex

    NOTE: creating the SMB share on Windows requires an elevated
    (Run as Administrator) PowerShell session.


=====================================
OPTION 2: POLYGLOT SINGLE FILE (biglink.sh)
=====================================

One file, works for all OS's. You choose which section runs based on
which OS you are already on - the file itself can't auto-detect before
you've picked your shell.

--- On macOS or Linux: ---

    sed -n '/#===BASH-START===/,/#===BASH-END===/p' biglink.sh | bash

    or from a hosted URL:
    curl -sSL <your-hosted-url>/biglink.sh | sed -n '/#===BASH-START===/,/#===BASH-END===/p' | bash


--- On Windows (PowerShell): ---

    $c = Get-Content biglink.sh
    $s = ($c | Select-String -Pattern '#===PWSH-START===').LineNumber
    $e = ($c | Select-String -Pattern '#===PWSH-END===').LineNumber
    Invoke-Expression ($c[$s..($e-2)] -join "`n")

    or from a hosted URL:
    $c = (irm <your-hosted-url>/biglink.sh) -split "`n"
    $s = ($c | Select-String -Pattern '#===PWSH-START===').LineNumber
    $e = ($c | Select-String -Pattern '#===PWSH-END===').LineNumber
    Invoke-Expression ($c[$s..($e-2)] -join "`n")


=====================================
NOTES / TROUBLESHOOTING
=====================================

- Both machines must have the network interface set to
  "Obtain IP automatically" / DHCP before running (this is the OS default).
- APIPA (169.254.x.x self-assignment) can take up to ~60 seconds,
  especially on Windows - this is expected, not a bug.
- The share name used everywhere is "biglink" - change SHARE_NAME
  in the script if you want something else.
- macOS SMB share creation may require you to manually enable
  File Sharing once via System Settings > Sharing > File Sharing > + 
  if the `sharing` CLI command is blocked on your macOS version.
- Windows share creation (New-SmbShare) requires admin rights.
- If discovery times out (120s) with "No peer found", check:
    arp -a          (macOS/Linux)
    arp -a          (Windows, same command)
  to see if the other machine's link-local IP shows up at all -
  if not, it's a cabling/interface issue, not a script issue.
- nc (netcat) must be present on macOS/Linux for setup-mac.sh /
  biglink.sh bash section to work. It ships by default on macOS
  and most Linux desktop distros (confirm with: which nc).

WHAT PERSISTS IF YOU NEVER RUN CLEANUP:
- macOS: SMB File Sharing stays enabled on $HOME, reachable from
  ANY network you connect to afterward, not just this direct link.
- Windows: the "biglink" share on C:\ (Everyone, full access) stays
  active, and SMB signing/encryption stays disabled machine-wide,
  until you run option 2 or the cleanup commands manually.
- Both: a mapped drive (Z: on Windows, /Volumes/biglink or /mnt/biglink
  on macOS/Linux) will just show as disconnected/unavailable next time
  if the peer isn't there - annoying but not dangerous by itself.

Bottom line: always run option "2) Destroy" on both machines at the
end of a session.
