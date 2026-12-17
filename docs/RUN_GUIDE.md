# How to run SENTINEL-X on Windows with WSL Ubuntu

## 0. What you need
* Windows 10/11 with **WSL** and **Ubuntu** installed (you already have it).
* A terminal: open **Ubuntu** from the Start menu, or **Windows Terminal → Ubuntu**.
* Nothing else - Sentinel-X uses only tools that come with Ubuntu.

## 1. Put the project in your Linux home (important)
Running from `/mnt/c/...` (the Windows drive) is slow and loses the executable flag. Copy it into Linux:

**Option A - from Windows Explorer:** type `\\wsl$\Ubuntu\home\<your-username>` in the Explorer address bar and drag `SENTINEL-X.zip` there.

**Option B - from the Ubuntu terminal** (zip is in your Windows Downloads folder):
```bash
cp /mnt/c/Users/<WindowsUserName>/Downloads/SENTINEL-X.zip ~/
```

## 2. Unzip and install
```bash
cd ~
sudo apt update && sudo apt install -y unzip      # only if unzip is missing
unzip SENTINEL-X.zip
cd SENTINEL-X
bash install.sh
```
`install.sh` repairs Windows line endings, makes scripts executable and checks required tools.
Answer `n` (or `y`) to the optional `sentinel-x` shortcut question.

## 3. Start it
```bash
./main.sh
```
* Make the terminal window large (maximise it). Minimum 76×22, best 110×32+.
* First start: it records a **security baseline** (a snapshot of "normal for now").
* Use arrow keys + Enter. `Q`/`Esc` goes back. `H` shows help.

## 4. Handy commands
```bash
./main.sh --check              # are all tools present?
./main.sh --scan               # one security scan in the terminal
./main.sh --report full html   # create the pretty HTML report
./main.sh --snapshot           # dashboard as plain text
tests/run_tests.sh             # run all self-tests
```

## 5. Open the HTML report in Windows
Reports are saved in `~/sentinel-x-reports/`. From the Ubuntu terminal:
```bash
explorer.exe ~/sentinel-x-reports          # opens the folder in Windows Explorer
```
or in the app: **Report Generator → Full report - HTML** and answer *yes* to "Open in Windows browser".

## 6. Taking screenshots for your report
Use `Win + Shift + S`. Suggested shots: main menu, dashboard, process details, network connections,
Security Center overview, an alert's detail page, system health, HTML report, `tests/run_tests.sh` output.
Avoid showing private IPs/usernames if you share them publicly.

## 7. Troubleshooting
| Problem | Fix |
|---------|-----|
| `bash\r: No such file` / `bad interpreter` | Windows line endings. Run `bash install.sh` (it repairs them), or `sed -i 's/\r$//' *.sh */*.sh` |
| `Permission denied: ./main.sh` | `bash install.sh`, or run with `bash main.sh` |
| Box characters look like `?` or `â”€` | Run `./main.sh --ascii`, or `export LANG=C.UTF-8` |
| "Terminal too small" | Maximise the window / zoom out (Ctrl + mouse wheel) |
| No colours | Use Windows Terminal; or `COLOR="on"` in Administration → Settings |
| Many "unavailable" notes | Normal on WSL (no systemd/auth logs). They are explained on screen |
| Want to see more processes' sockets | Run `sudo ./main.sh` (optional; never required) |
| Reset everything | `bash uninstall.sh` (asks before deleting) |

## 8. WSL limitation to mention in your viva
Inside WSL, Sentinel-X monitors the **Linux environment** (its processes, its network namespace, the memory
given to the WSL VM). It does **not** see Windows processes or Windows network connections. The program says so on screen.
