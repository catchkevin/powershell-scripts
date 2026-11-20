# url_connectivity_linux.sh - How to run on a Linux host

This is the Linux version of **`url connectivity.ps1`**. It asks the same
questions, has the same three test modes, uses the same curl options for
every request, and writes the same TXT / CSV / JSON logs. You do **not** need
to know Linux to use it. Follow the steps below in order and copy/paste the
commands exactly.

---

## What it does

It checks whether **this Linux host** can reach one or more web addresses
(URLs) using `curl`, once or constantly on a timer. For example, "can this
server load `https://portal.domain.com` right now, and how long does it take?"

For each URL you get one line on screen:

```
10.28.2026 | 02:15:07 PM | Portal | SCR:linuxhost01_10.20.1.15 | Dest:portal.domain.com_10.20.5.40 | https://portal.domain.com | Status: 200 | 182 ms | SUCCESS
```

| Part        | Meaning                                                              |
|-------------|----------------------------------------------------------------------|
| `SCR:`      | The Linux host you ran the script on (name_IP)                       |
| `Dest:`     | The web server's name and IP address                                 |
| `Status:`   | The HTTP status code the server answered with (`0` = no answer)      |
| `ms`        | How long the request took, in milliseconds                           |
| `SUCCESS`   | Status 200-399 (green). Anything else is `FAILED` (red) with the reason |

**Test modes:**

| Option | Mode               | Use it when                                         |
|--------|--------------------|-----------------------------------------------------|
| `1`    | Single URL         | You have one URL to test                            |
| `2`    | Multiple URLs      | You want to type in 2-10 URLs, one at a time        |
| `3`    | Input file (CSV)   | You have a list of URLs in a file                   |

**curl options used for every request:** `curl -I -s -S <url>`

- `-I` = HEAD request (asks for headers only - fast, no page download)
- `-s` = hide curl's progress meter
- `-S` = still show curl's error message if it fails

---

## Before you start - what you need

- A login (username + password or SSH key) to the Linux host. **You do not
  need root / sudo** to run this script.
- The file `url_connectivity_linux.sh` from this folder.
- An SSH connection to the Linux host. From Windows you can use **Windows
  Terminal / PowerShell** (`ssh youruser@linuxhost`), **PuTTY**, or
  **MobaXterm**.
- `curl` on the Linux host. It is installed on almost every Linux server.
  The script tells you if it is missing (see Troubleshooting).

In the commands below, replace:

- `youruser` with your Linux username
- `linuxhost` with the Linux server's name or IP address

---

## Step 1 - Copy the script to the Linux host

Pick **one** of these options.

### Option A - `scp` from Windows PowerShell (built into Windows 10/11)

Open **PowerShell on your Windows PC** (not on the Linux host) and run:

```powershell
scp "C:\vsprojects ludwig\scripts\powershell scripts\powershell-scripts\connectivity\linux\url_connectivity_linux.sh" youruser@linuxhost:~/
```

Type your Linux password when asked. The file lands in your home folder on
the Linux host (`~` means "my home folder", e.g. `/home/youruser`).

### Option B - WinSCP (drag and drop)

1. Open WinSCP, connect to `linuxhost` with your Linux login.
2. Drag `url_connectivity_linux.sh` from the left (Windows) pane into your home
   folder on the right (Linux) pane.

### Option C - Paste the contents (no file transfer allowed)

1. Log in to the Linux host (see Step 2) and run:
   ```bash
   nano ~/url_connectivity_linux.sh
   ```
2. On Windows, open `url_connectivity_linux.sh` in Notepad / VS Code, press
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
ls -l url_connectivity_linux.sh
```

---

## Step 3 - Fix Windows line endings (do this once)

Files copied from Windows can carry hidden Windows line endings that stop
bash scripts from running. This command removes them and is safe to run
even if the file is already fine:

```bash
sed -i 's/\r$//' url_connectivity_linux.sh
```

---

## Step 4 - Make the script runnable (do this once)

```bash
chmod +x url_connectivity_linux.sh
```

---

## Step 5 - Run it

```bash
./url_connectivity_linux.sh
```

If you get "Permission denied" (some servers block running files from your
home folder), this works too:

```bash
bash url_connectivity_linux.sh
```

> **Do not** run it with `sh url_connectivity_linux.sh` - it must be `bash`.

---

## Step 6 - Answer the prompts

Each prompt shows the valid choices in brackets. Type the letter/number and
press **Enter**. Answers are not case sensitive.

| Prompt                                   | What to type                                               |
|------------------------------------------|------------------------------------------------------------|
| `[Y]es \| [E]xit`                        | `y` to continue                                            |
| `Clear the terminal?` `[Y]es \| [N]o`    | `y` or `n`                                                 |
| `Test Mode: [1] ... [2] ... [3] ...`     | `1`, `2`, or `3` (see modes above)                         |
| `Enter the URL` *(mode 1)*               | e.g. `https://portal.domain.com/login`. If you leave off `https://` it is added for you. |
| `Enter URL #1`, `#2 \| [D]one` *(mode 2)*| One URL per prompt. Type `d` (or just press Enter) when finished. Max 10. |
| `Enter the path to the input CSV file` *(mode 3)* | e.g. `~/urls.csv` (see "Input file" below)        |
| `Enter interval in seconds`              | `0` = test once and stop. `30` = repeat every 30 s until you press Ctrl+C |
| `Enter comment`                          | Optional label shown on each line - press Enter to skip    |
| `Output Mode: [S]creen \| [L]og File \| [B]oth` | `s` = screen only, `l` = log file only, `b` = both (recommended) |
| `Log Format: [T]XT \| [C]SV \| [J]SON \| [A]ll` | `c` for CSV (opens in Excel), or `a` for all three    |
| `Log Folder: [D]efault \| [C]ustom`      | `d` = a `Logs` folder next to the script                   |
| `Enable debug logging?`                  | `n` normally. `y` saves curl's full raw response for troubleshooting |

### Example - watch two URLs every 60 seconds

```
 Test Mode: [1] Single URL | [2] Multiple URLs (up to 10) | [3] Input file: 2
 Enter up to 10 URLs. Type D (or press Enter) when done.
 Enter URL #1: https://portal.domain.com
 Enter URL #2 | [D]one: https://10.20.5.40/intranetservice
 Enter URL #3 | [D]one: d
 Enter interval in seconds ("0" = run once): 60
 Enter comment for all URLs (optional - press Enter to skip): Outage watch
 Output Mode: [S]creen | [L]og File | [B]oth: b
 Log Format: [T]XT | [C]SV | [J]SON | [A]ll: c
 Log Folder: [D]efault | [C]ustom: d
 Enable debug logging? [Y]es | [N]o: n
```

Press **Ctrl+C** when you want it to stop.

---

## Input file (mode 3)

A plain text file, one URL per line, optional comment after a comma:

```
URL,Comment
https://portal.domain.com,Public portal
https://10.0.5.45/intranetservice,
#https://disabled.domain.com,Skipped
```

- The header line is optional.
- Comment is optional.
- Lines starting with `#` are skipped - handy for turning a URL off without
  deleting it.
- A CSV saved from Excel or Notepad on Windows works fine.

**To create the file directly on the Linux host:**

```bash
nano ~/urls.csv
```

Paste your lines, then **Ctrl+O**, **Enter**, **Ctrl+X**. At the script's
file prompt, type `~/urls.csv`.

You can also copy a CSV from Windows the same way as Step 1, Option A.

---

## Running continuously and stopping

- Enter an interval above `0` (e.g. `60`) to keep curling the URL(s) until
  you stop it.
- **Press Ctrl+C to stop.** The script still writes the session end to the
  log and prints the summary.

### Keep it running after you disconnect (optional)

If you close your SSH window, the script stops. To leave it running, start
it inside `tmux` (usually pre-installed):

```bash
tmux new -s urltest
```

Then run the script as normal. To leave it running in the background, press
**Ctrl+B**, let go, then press **D**. You can now close SSH.

To come back to it later (after logging in again):

```bash
tmux attach -t urltest
```

If `tmux` is not installed, `screen -S urltest` works the same way (detach
with **Ctrl+A** then **D**, reattach with `screen -r urltest`).

---

## Logs

With the default folder, logs are written to a `Logs` folder next to the
script, e.g. `/home/youruser/Logs/`. File names include the UTC date, and a
new file starts automatically each UTC day:

```
url_connectivity_linux_sh_portal_domain_com_20261028.csv      (mode 1)
url_connectivity_linux_sh_multipleurls_20261028.csv           (modes 2 and 3)
```

Each log line records the URL, resolved IP, HTTP status, curl exit code,
response time in ms, and the error (if any).

**List the log files:**

```bash
ls -l ~/Logs
```

**Read a log** (press `q` to quit, arrow keys / space to scroll):

```bash
less ~/Logs/url_connectivity_linux_sh_multipleurls_20261028.txt
```

**Watch a log live while the script runs** in another SSH window (Ctrl+C to stop watching):

```bash
tail -f ~/Logs/url_connectivity_linux_sh_multipleurls_20261028.txt
```

**Copy the logs back to your Windows PC** - run this in PowerShell **on Windows**:

```powershell
scp -r youruser@linuxhost:~/Logs "$env:USERPROFILE\Downloads\linux-url-logs"
```

---

## Changing the curl options

The options are on one line near the top of the script:

```bash
CURL_ARGS=(-I -s -S)
```

To edit it on the Linux host:

```bash
nano ~/url_connectivity_linux.sh
```

Common changes:

| Add      | Why                                                                                   |
|----------|---------------------------------------------------------------------------------------|
| `-k`     | Skip the certificate check. Needed for `https://<IP address>/...` URLs and internal/self-signed certificates (curl error 60). Example: `CURL_ARGS=(-I -s -S -k)` |
| `--max-time 10` | Give up on a URL after 10 seconds instead of waiting a long time. Example: `CURL_ARGS=(-I -s -S --max-time 10)` |

Save with **Ctrl+O**, **Enter**, **Ctrl+X**. Every URL then uses the new options.

---

## Troubleshooting

| Message / problem                                                      | Fix                                                        |
|------------------------------------------------------------------------|------------------------------------------------------------|
| `/usr/bin/env: 'bash\r': No such file or directory` or `$'\r': command not found` | Windows line endings - run Step 3 again.        |
| `Permission denied` when running `./url_connectivity_linux.sh`               | Run Step 4, or use `bash url_connectivity_linux.sh`.             |
| `This script must be run with bash`                                    | You used `sh ...` - use `bash url_connectivity_linux.sh`.        |
| `curl was not found`                                                   | Ask the Linux admin to install it: `sudo apt install curl` (Ubuntu/Debian) or `sudo dnf install curl` (RHEL/Rocky/Alma). |
| `Cannot create or write to log folder`                                 | At the Log Folder prompt choose `c` and enter `~/Logs`.    |
| `FAILED (curl: (6) Could not resolve host ...)`                        | DNS can't find that name from this host.                   |
| `FAILED (curl: (7) Failed to connect ...)`                             | Server down, wrong port, or a firewall is blocking.        |
| `FAILED (curl: (28) ... timed out)`                                    | No answer in time - usually a firewall dropping traffic.   |
| `FAILED (curl: (35) ...)` or `(60) SSL certificate problem`            | Certificate/TLS issue - for internal or IP-address URLs add `-k` (see above). |
| `Status: 401` / `403`                                                  | The server answered but requires login / denied access - network path is fine. |
| `Status: 404`                                                          | The server answered but that path doesn't exist - check the URL. |
| `Status: 405`                                                          | The server doesn't allow HEAD requests. The server is reachable; remove `-I` from `CURL_ARGS` if you need a 200. |
| `Status: 500`-`599`                                                    | The server answered with an error on its side.             |
| Colors look like `[32m` codes                                          | Your terminal doesn't support colors - results are still correct. |

---

## Differences from the Windows (.ps1) version

- Run with `./url_connectivity_linux.sh` instead of `.\url connectivity.ps1`.
- Uses Linux `curl` instead of Windows `curl.exe` - the options are the same.

---

## Cheat sheet

```bash
sed -i 's/\r$//' url_connectivity_linux.sh
```

```bash
chmod +x url_connectivity_linux.sh
```

```bash
./url_connectivity_linux.sh
```

```bash
ls -l ~/Logs
```
