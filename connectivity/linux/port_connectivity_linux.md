# port_connectivity_linux.sh - How to run on a Linux host

This is the Linux version of **`port connectivity.ps1`**. It asks the same
questions, has the same three test modes, and writes the same TXT / CSV / JSON
logs. You do **not** need to know Linux to use it. Follow the steps below in
order and copy/paste the commands exactly.

---

## What it does

It tests whether **this Linux host** can open a TCP connection to one or more
targets (IP address or DNS name) on one or more ports. For example, "can this
server reach `db01` on port 1433?"

For each target you get one line on screen:

```
10.28.2026 | 02:15:07 PM | my comment | SCR:linuxhost01_10.20.1.15 | Dest:db01.domain.local_10.20.5.40 | Good: 443 1433 | Failed: 22
```

| Part        | Meaning                                                       |
|-------------|---------------------------------------------------------------|
| `SCR:`      | The Linux host you ran the script on (name_IP)                |
| `Dest:`     | The target you tested (name_IP)                               |
| `Good:`     | Ports that connected (green)                                  |
| `Failed:`   | Ports that were refused or timed out after 5 seconds (red)    |

**Test modes:**

| Option | Mode               | Use it when                                            |
|--------|--------------------|--------------------------------------------------------|
| `1`    | Single target      | You have one IP/DNS name to test                       |
| `2`    | Multiple targets   | You want to type in 2-10 targets, one at a time        |
| `3`    | Input file (CSV)   | You have a list of targets in a file                   |

---

## Before you start - what you need

- A login (username + password or SSH key) to the Linux host. **You do not
  need root / sudo** to run this script.
- The file `port_connectivity_linux.sh` from this folder.
- An SSH connection to the Linux host. From Windows you can use **Windows
  Terminal / PowerShell** (`ssh youruser@linuxhost`), **PuTTY**, or
  **MobaXterm**.

In the commands below, replace:

- `youruser` with your Linux username
- `linuxhost` with the Linux server's name or IP address

---

## Step 1 - Copy the script to the Linux host

Pick **one** of these options.

### Option A - `scp` from Windows PowerShell (built into Windows 10/11)

Open **PowerShell on your Windows PC** (not on the Linux host) and run:

```powershell
scp "C:\vsprojects ludwig\scripts\powershell scripts\powershell-scripts\connectivity\linux\port_connectivity_linux.sh" youruser@linuxhost:~/
```

Type your Linux password when asked. The file lands in your home folder on
the Linux host (`~` means "my home folder", e.g. `/home/youruser`).

### Option B - WinSCP (drag and drop)

1. Open WinSCP, connect to `linuxhost` with your Linux login.
2. Drag `port_connectivity_linux.sh` from the left (Windows) pane into your home
   folder on the right (Linux) pane.

### Option C - Paste the contents (no file transfer allowed)

1. Log in to the Linux host (see Step 2) and run:
   ```bash
   nano ~/port_connectivity_linux.sh
   ```
2. On Windows, open `port_connectivity_linux.sh` in Notepad / VS Code, press
   **Ctrl+A** then **Ctrl+C**.
3. In the nano window, **right-click** (PuTTY / Windows Terminal paste).
4. Save and exit nano: press **Ctrl+O**, **Enter**, then **Ctrl+X**.

---

## Step 2 - Log in to the Linux host

From Windows PowerShell (or use PuTTY / MobaXterm):

```powershell
ssh youruser@linuxhost
```

You are now typing commands **on the Linux host**. Every command from here
on is run there.

Go to your home folder (where the script was copied):

```bash
cd ~
```

Check the file is there:

```bash
ls -l port_connectivity_linux.sh
```

---

## Step 3 - Fix Windows line endings (do this once)

Files copied from Windows can carry hidden Windows line endings that stop
bash scripts from running. This command removes them and is safe to run
even if the file is already fine:

```bash
sed -i 's/\r$//' port_connectivity_linux.sh
```

---

## Step 4 - Make the script runnable (do this once)

```bash
chmod +x port_connectivity_linux.sh
```

---

## Step 5 - Run it

```bash
./port_connectivity_linux.sh
```

If you get "Permission denied" (some servers block running files from your
home folder), this works too:

```bash
bash port_connectivity_linux.sh
```

> **Do not** run it with `sh port_connectivity_linux.sh` - it must be `bash`.

---

## Step 6 - Answer the prompts

Each prompt shows the valid choices in brackets. Type the letter/number and
press **Enter**. Answers are not case sensitive.

| Prompt                                   | What to type                                               |
|------------------------------------------|------------------------------------------------------------|
| `[Y]es \| [E]xit`                        | `y` to continue                                            |
| `Clear the terminal?` `[Y]es \| [N]o`    | `y` or `n`                                                 |
| `Test Mode: [1] ... [2] ... [3] ...`     | `1`, `2`, or `3` (see modes above)                         |
| `Enter the URL / IP` *(mode 1)*          | One IP or DNS name, e.g. `10.20.5.40` or `db01.domain.local` |
| `Enter target #1`, `#2 \| [D]one` *(mode 2)* | One target per prompt. Type `d` (or just press Enter) when finished. Max 10. |
| `Enter the path to the input CSV file` *(mode 3)* | e.g. `~/targets.csv` (see "Input file" below)       |
| `Enter port(s)`                          | One or more ports, comma or space separated: `443 80 22`   |
| `Enter interval in seconds`              | `0` = test once and stop. `30` = repeat every 30 s until you press Ctrl+C |
| `Enter comment`                          | Optional label shown on each line - press Enter to skip    |
| `Output Mode: [S]creen \| [L]og File \| [B]oth` | `s` = screen only, `l` = log file only, `b` = both (recommended) |
| `Log Format: [T]XT \| [C]SV \| [J]SON \| [A]ll` | `c` for CSV (opens in Excel), or `a` for all three    |
| `Log Folder: [D]efault \| [C]ustom`      | `d` = a `Logs` folder next to the script                   |
| `Enable debug logging?`                  | `n` unless asked to troubleshoot                           |

### Example - test two servers on ports 443 and 1433, once

```
 Test Mode: [1] Single target | [2] Multiple targets (up to 10) | [3] Input file: 2
 Enter up to 10 targets (IP/DNS). Type D (or press Enter) when done.
 Enter target #1: db01.domain.local
 Enter target #2 | [D]one: 10.20.5.41
 Enter target #3 | [D]one: d
 Enter port(s) to test against ALL targets - comma or space separated (e.g. 443 80 22): 443 1433
 Enter interval in seconds ("0" = run once): 0
 Enter comment for all targets (optional - press Enter to skip): SQL check
 Output Mode: [S]creen | [L]og File | [B]oth: b
 Log Format: [T]XT | [C]SV | [J]SON | [A]ll: c
 Log Folder: [D]efault | [C]ustom: d
 Enable debug logging? [Y]es | [N]o: n
```

---

## Input file (mode 3)

A plain text file, one target per line:

```
Target,Ports,Comment
server01.domain.local,80 443 3389,
10.0.5.45,,Backup link check
server02.domain.local,22,
```

- The header line is optional.
- **Ports column is optional.** If filled in, it replaces the ports you typed
  at the prompt *for that line only*. Leave it empty to use the prompt ports.
- Comment is optional.
- Lines starting with `#` are skipped.
- A CSV saved from Excel or Notepad on Windows works fine.

**To create the file directly on the Linux host:**

```bash
nano ~/targets.csv
```

Paste your lines, then **Ctrl+O**, **Enter**, **Ctrl+X**. At the script's
file prompt, type `~/targets.csv`.

You can also copy a CSV from Windows the same way as Step 1, Option A.

---

## Running continuously and stopping

- Enter an interval above `0` (e.g. `60`) to repeat the tests until you stop it.
- **Press Ctrl+C to stop.** The script still writes the session end to the
  log and prints the summary.

### Keep it running after you disconnect (optional)

If you close your SSH window, the script stops. To leave it running, start
it inside `tmux` (usually pre-installed):

```bash
tmux new -s porttest
```

Then run the script as normal. To leave it running in the background, press
**Ctrl+B**, let go, then press **D**. You can now close SSH.

To come back to it later (after logging in again):

```bash
tmux attach -t porttest
```

If `tmux` is not installed, `screen -S porttest` works the same way (detach
with **Ctrl+A** then **D**, reattach with `screen -r porttest`).

---

## Logs

With the default folder, logs are written to a `Logs` folder next to the
script, e.g. `/home/youruser/Logs/`. File names include the UTC date, and a
new file starts automatically each UTC day:

```
port_connectivity_linux_sh_db01_domain_local_20261028.csv      (mode 1)
port_connectivity_linux_sh_multiplehosts_20261028.csv          (modes 2 and 3)
```

**List the log files:**

```bash
ls -l ~/Logs
```

**Read a log** (press `q` to quit, arrow keys / space to scroll):

```bash
less ~/Logs/port_connectivity_linux_sh_multiplehosts_20261028.txt
```

**Watch a log live while the script runs** in another SSH window (Ctrl+C to stop watching):

```bash
tail -f ~/Logs/port_connectivity_linux_sh_multiplehosts_20261028.txt
```

**Copy the logs back to your Windows PC** - run this in PowerShell **on Windows**:

```powershell
scp -r youruser@linuxhost:~/Logs "$env:USERPROFILE\Downloads\linux-port-logs"
```

---

## Troubleshooting

| Message / problem                                                      | Fix                                                        |
|------------------------------------------------------------------------|------------------------------------------------------------|
| `/usr/bin/env: 'bash\r': No such file or directory` or `$'\r': command not found` | Windows line endings - run Step 3 again.        |
| `Permission denied` when running `./port_connectivity_linux.sh`              | Run Step 4, or use `bash port_connectivity_linux.sh`.            |
| `This script must be run with bash`                                    | You used `sh ...` - use `bash port_connectivity_linux.sh`.       |
| `requires bash 4 or newer`                                             | Very old system - ask the Linux admin.                     |
| `The 'timeout' command was not found`                                  | Ask the Linux admin to install `coreutils`.                |
| `Cannot create or write to log folder`                                 | At the Log Folder prompt choose `c` and enter `~/Logs`.    |
| Every target shows `_UnresolvedIP`                                     | The host cannot resolve that DNS name - check DNS, or test by IP. |
| Target shows `NoPTR_10.x.x.x`                                          | Normal - the IP has no reverse-DNS name. The test still runs. |
| Port says Failed, `Connection refused`                                 | The target is reachable but nothing is listening on that port. |
| Port says Failed, `Connection timed out after 5 seconds`               | A firewall is likely dropping the traffic, or the host is down. |
| Colors look like `[32m` codes                                          | Your terminal doesn't support colors - results are still correct. |

---

## Differences from the Windows (.ps1) version

- Run with `./port_connectivity_linux.sh` instead of `.\port connectivity.ps1`.
- In **Log File only** mode the per-target lines are not printed to the
  screen (they go to the log); the summary still prints at the end.
- The summary lists each test once with a count, e.g. `(x12)`, so long
  continuous runs stay readable.
- The connection timeout (5 seconds) can be changed at the top of the script:
  `TCP_TIMEOUT=5`.

---

## Cheat sheet

```bash
sed -i 's/\r$//' port_connectivity_linux.sh
```

```bash
chmod +x port_connectivity_linux.sh
```

```bash
./port_connectivity_linux.sh
```

```bash
ls -l ~/Logs
```
