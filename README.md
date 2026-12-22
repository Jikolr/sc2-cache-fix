# SC2 Cache Mitigation (`SC2-Cache-Mitigation.ps1`)

An experimental Windows PowerShell script that applies a reversible, granular **NTFS write-deny rule** to the StarCraft II / Battle.net temporary cache folder (`%ProgramData%\Blizzard Entertainment\Battle.net\Cache\TMP`) for your current Windows account.

> [!CAUTION]
> **Important Security Disclaimer**
> - This script is an **experimental mitigation**, **NOT** a verified fix for the reported StarCraft II security issue.
> - **Do not** use this script as a reason to launch a potentially vulnerable game.
> - Keep Windows Defender (or your antivirus software) enabled.
> - This rule only restricts **new writes** to `Battle.net\Cache\TMP` by the Windows account running the script. It does **not** guarantee protection against existing cached content, other processes or accounts, other file paths, directory replacement, or memory-based exploitation.

---

## What This Script Does (and Does Not Do)

- **Does:**
  - Checks that StarCraft II, Battle.net, and the Battle.net Update Agent are closed.
  - Verifies that the target cache path exists and contains no symlinks or junctions (reparse points).
  - Backs up the original NTFS directory permissions (DACL) before making any changes.
  - Applies a targeted NTFS `Deny` write rule to `Battle.net\Cache\TMP` for your current Windows user SID.
  - Verifies that the rule is present, and provides a one-step `Disable` action to restore the exact original permissions from the backup.
- **Does NOT:**
  - Modify StarCraft II or Battle.net game files.
  - Change Windows Defender or firewall settings.
  - Delete maps or existing cache files.
  - Access the network.

---

## Requirements

- **OS:** Windows 10 or Windows 11
- **Shell:** Windows PowerShell 5.1 or newer
- **Privileges:** **Administrator** (elevated PowerShell) running under your **gaming Windows account**
  > [!IMPORTANT]
  > The script applies the NTFS deny rule to the Windows account currently running the PowerShell session. If your gaming account is a standard (non-admin) user and UAC prompts you to elevate with a *different* administrator account, the script will target that administrator account instead of your gaming account. Always verify the `Account:` line printed by the script.
- **Existing Cache Folder:** `%ProgramData%\Blizzard Entertainment\Battle.net\Cache\TMP` must already exist. The script will not create it.
- **Closed Processes:** StarCraft II (`SC2*`), `Battle.net`, and `Agent` (Battle.net Update Agent) must be completely closed before enabling or disabling.

---

## Quick Start

1. **Download the script** (`SC2-Cache-Mitigation.ps1`) by cloning this repository or downloading the raw file from GitHub.
2. **Close StarCraft II and Battle.net completely** (right-click the Battle.net icon in the Windows system tray and choose **Exit**). If the script still detects `Agent.exe`, end **Blizzard Update Agent** in Task Manager.
3. **Open Windows PowerShell as Administrator:**
   - Open the Start Menu, type `Windows PowerShell`, right-click it, and select **Run as administrator**.
4. **Navigate to the folder where you saved the script**, for example:
   ```powershell
   cd "$env:USERPROFILE\Downloads"
   ```
5. **Run the script** using the bypass command below (this avoids Windows' unsigned-script execution policy block without permanently changing your system settings):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1
   ```
6. Choose an option from the interactive menu:
   ```text
   1. Enable the write restriction
   2. Disable and restore original permissions
   3. Show status
   4. Exit
   ```

---

## Fixing PowerShell Execution Policy and Unsigned Script Errors

When you download a `.ps1` script from the internet and try to run `.\SC2-Cache-Mitigation.ps1` directly, Windows PowerShell often blocks it with an error like:

```text
.\SC2-Cache-Mitigation.ps1 : File C:\Users\<You>\Downloads\SC2-Cache-Mitigation.ps1 cannot be loaded.
The file C:\Users\<You>\Downloads\SC2-Cache-Mitigation.ps1 is not digitally signed. You cannot run this
script on the current system. For more information about running scripts and setting execution policy, see
about_Execution_Policies at https:/go.microsoft.com/fwlink/?LinkID=135170.
    + CategoryInfo          : SecurityError: (:) [], PSSecurityException
    + FullyQualifiedErrorId : UnauthorizedAccess
```

This happens because Windows restricts running unsigned or downloaded PowerShell scripts by default (for example under the `Restricted`, `AllSigned`, or `RemoteSigned` execution policies) and marks downloaded files with a "Mark-of-the-Web" flag.

You do **not** need to permanently disable PowerShell security to run this script. Use either of the safe temporary methods below in an **Administrator PowerShell** window:

### Option 1: One-Time Bypass (Recommended)

Runs this single command with a temporary bypass—no system-wide settings are changed:

```powershell
powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1
```

You can also pass `-Action` directly:

```powershell
powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1 -Action Enable
```

### Option 2: Unblock the File & Bypass for the Current PowerShell Window Only

If you prefer calling `.\SC2-Cache-Mitigation.ps1` directly multiple times in the same PowerShell session:

```powershell
Unblock-File -Path .\SC2-Cache-Mitigation.ps1
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\SC2-Cache-Mitigation.ps1
```

- `Unblock-File` removes the Windows "downloaded from the internet" flag (equivalent to right-clicking the file -> **Properties** -> checking **Unblock** -> **Apply**).
- `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` relaxes the policy **only for the currently open PowerShell window**. Closing the window automatically returns your system to its default policy.

> [!NOTE]
> Running `Unblock-File` alone is enough on systems using `RemoteSigned`, but will still fail if your system policy is `AllSigned` or `Restricted`. Using `-ExecutionPolicy Bypass` (Option 1 or Option 2) works across all local execution policies unless overridden by a corporate Group Policy.

---

## Command-Line Usage

In addition to the interactive menu (the default), you can pass the `-Action` parameter (`Menu`, `Enable`, `Disable`, or `Status`):

| Action | Command | Description |
| :--- | :--- | :--- |
| **Interactive Menu** | `powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1` | Opens the 4-option interactive menu. |
| **Enable** | `powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1 -Action Enable` | Backs up original ACLs, applies the write-deny rule, and verifies it. |
| **Status** | `powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1 -Action Status` | Displays the active Windows account, target path, backup status, and whether the deny rule is present. |
| **Disable** | `powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1 -Action Disable` | Restores original permissions from the ACL backup, verifies removal, and archives the backup file. |

---

## How It Works (Technical Details)

For transparency and easy auditing, here is exactly what `SC2-Cache-Mitigation.ps1` executes:

1. **Target Path:**
   ```text
   %ProgramData%\Blizzard Entertainment\Battle.net\Cache\TMP
   ```
   *(Usually `C:\ProgramData\Blizzard Entertainment\Battle.net\Cache\TMP`)*

2. **ACL Backup Location:**
   ```text
   %LOCALAPPDATA%\SC2-Cache-Mitigation\TMP-original-<YOUR-SID>.acl
   ```
   Before modifying permissions, the script runs `icacls TMP /save "<BackupPath>"` from inside the `Cache` directory. It refuses to overwrite an existing backup file.

3. **NTFS Deny Rule Applied (`Enable`):**
   ```text
   icacls "<TMP>" /deny "*<YOUR-SID>:(OI)(CI)(WD,AD,WEA,WA)"
   ```
   - `*<YOUR-SID>` — Targets only your current Windows account's Security Identifier (SID).
   - `(OI)` — **Object Inherit:** applies to files inside the folder.
   - `(CI)` — **Container Inherit:** applies to subfolders inside the folder.
   - `WD` — Deny **WriteData / Create Files**.
   - `AD` — Deny **AppendData / Create Folders**.
   - `WEA` — Deny **WriteExtendedAttributes**.
   - `WA` — Deny **WriteAttributes**.

   Read access is left intact so existing files can still be read if needed, while new write/create operations by your account in `TMP` are denied.

4. **Restoring Permissions (`Disable`):**
   - Runs `icacls "<Cache>" /restore "<BackupPath>"` to restore the exact original directory DACL.
   - Confirms no explicit `Deny` rule remains for your SID.
   - Archives the restored backup file as `TMP-original-<YOUR-SID>.acl.restored-yyyyMMdd-HHmmssfff` so you keep an audit trail.

---

## Troubleshooting

| Error / Situation | Cause & Solution |
| :--- | :--- |
| **`... cannot be loaded. The file ... is not digitally signed.`** | Blocked by PowerShell execution policy. Run with `powershell -ExecutionPolicy Bypass -File .\SC2-Cache-Mitigation.ps1` (see [Fixing PowerShell Execution Policy and Unsigned Script Errors](#fixing-powershell-execution-policy-and-unsigned-script-errors)). |
| **`The script 'SC2-Cache-Mitigation.ps1' cannot be run because it contains a "#requires" statement for running as Administrator.`** | PowerShell is not elevated. Close it and open **Windows PowerShell** using **Run as administrator**. |
| **`Close SC2 and Battle.net (including its update agent) before changing permissions.`** | One of `SC2*.exe`, `Battle.net.exe`, or `Agent.exe` is still running. Exit Battle.net from the system tray and end any leftover `Agent.exe` process in Task Manager. |
| **`Cache directory is missing or inaccessible`** | `C:\ProgramData\Blizzard Entertainment\Battle.net\Cache\TMP` does not exist yet (or is inaccessible). Verify your Battle.net installation path. |
| **`An original ACL backup already exists.`** | The mitigation was already enabled or a previous backup file exists in `%LOCALAPPDATA%\SC2-Cache-Mitigation\`. Run `-Action Status` to inspect or `-Action Disable` to restore before enabling again. |
| **`This account already has an explicit deny rule.`** | Your account already has an explicit NTFS deny entry on `TMP`. Restore your previous backup or inspect the folder's **Properties -> Security -> Advanced** permissions manually before running `Enable`. |
| **`Refusing to modify a reparse point`** | `TMP` or one of its parent folders is a symbolic link or directory junction. The script refuses to modify reparse points as a safety precaution. |
| **Game or Battle.net updates fail while enabled** | Blocking writes to `Cache\TMP` may interfere with map downloads, patching, or normal game/launcher behavior. Close SC2/Battle.net and run `-Action Disable` to restore original permissions. |
