#!/usr/bin/env bash
# tui-pty.test.sh — real PTY tests for dialog/whiptail/plain TUIs (Stage B + Stage A).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
command -v python3 >/dev/null 2>&1 || {
  echo "SKIP: python3 not installed"
  echo "PASS: tui-pty.test.sh"
  exit 0
}

python3 - "$ROOT" <<'PY'
import fcntl, os, pty, select, shutil, struct, subprocess, sys, tempfile, termios, time

ROOT = sys.argv[1]

STATE_HOME = tempfile.mkdtemp(prefix="tui-state-")

def run_pty(cmd, steps, env=None, rows=24, cols=80, timeout=20, tui=False):
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    e = os.environ.copy()
    e["TERM"] = "xterm-256color"
    e["LINES"] = str(rows)
    e["COLUMNS"] = str(cols)
    e["ESCDELAY"] = "25"
    # The menus hide the ai item under --no-ai: neither the host's NO_AI nor
    # its marker may shift them (and install.sh must never touch the real one).
    e.pop("NO_AI", None)
    e["XDG_STATE_HOME"] = STATE_HOME
    if env:
        e.update(env)
    proc = subprocess.Popen(
        cmd, stdin=slave, stdout=slave, stderr=slave,
        cwd=ROOT, env=e, preexec_fn=os.setsid, close_fds=True
    )
    os.close(slave)
    out = bytearray()

    def drain(max_wait, wait_for_data=False, quiet_after=0.15):
        end = time.time() + max_wait
        got_data = False
        last_rx = time.time()
        while time.time() < end:
            if proc.poll() is not None:
                break
            rem = end - time.time()
            r, _, _ = select.select([master], [], [], min(0.05, max(0, rem)))
            if r:
                try:
                    chunk = os.read(master, 4096)
                    if not chunk:
                        break
                    out.extend(chunk)
                    got_data = True
                    last_rx = time.time()
                except OSError:
                    break
            elif wait_for_data and got_data and (time.time() - last_rx) >= quiet_after:
                break

    def is_raw():
        # On Linux, tcgetattr on the master reports the slave's flags.
        return not (termios.tcgetattr(master)[3] & termios.ICANON)

    def wait_raw(max_wait=10.0):
        # A dialog/whiptail screen is ready for keys only once it has put the tty
        # in raw mode. Keys sent in the gap between two TUI processes land in
        # canonical mode, where ICRNL turns \r into \n and the new screen never
        # sees Enter (the cause of the old rc=-999 hangs). Returns as soon as the
        # screen is raw; the long cap only matters on a loaded machine.
        end = time.time() + max_wait
        stable = 0
        while time.time() < end and proc.poll() is None:
            stable = stable + 1 if is_raw() else 0
            if stable >= 2:
                return
            drain(0.03)

    def tui_pids():
        # Live (non-zombie) dialog/whiptail processes under the command (Linux /proc).
        kids = {}
        for d in os.listdir("/proc"):
            if not d.isdigit():
                continue
            try:
                with open(f"/proc/{d}/stat") as f:
                    st = f.read()
            except OSError:
                continue
            r = st.rfind(")")
            state, ppid = st[r + 2:].split()[:2]
            kids.setdefault(int(ppid), []).append((int(d), st[st.find("(") + 1:r], state))
        found, stack = set(), [proc.pid]
        while stack:
            for pid, comm, state in kids.get(stack.pop(), []):
                stack.append(pid)
                if comm in ("whiptail", "dialog") and state != "Z":
                    found.add(pid)
        return found

    def wait_closed(owners, max_wait=10.0):
        # Every TUI payload ends with a key that closes the screen (Enter, the
        # Cancel/Back button, ESC). The closing screen stays raw until it exits,
        # so wait_raw() alone could hand the next payload to it and lose it, and
        # the cooked gap before the next screen is too short to poll for. Wait
        # for the process that owned the screen when the keys were sent.
        end = time.time() + max_wait
        while owners and time.time() < end and proc.poll() is None and owners & tui_pids():
            drain(0.03)

    def flush():
        # Output the child wrote just before exiting is still buffered in the
        # pty; drain() stops as soon as the process is gone, so read it here.
        while True:
            r, _, _ = select.select([master], [], [], 0.05)
            if not r:
                return
            try:
                chunk = os.read(master, 4096)
            except OSError:
                return
            if not chunk:
                return
            out.extend(chunk)

    for delay, payload in steps:
        # Wait for the TUI screen to paint (up to max(delay, 3.0)s), then settle briefly.
        drain(max(delay, 3.0), wait_for_data=True, quiet_after=0.15)
        if tui:
            wait_raw()
        if proc.poll() is None and payload:
            owners = tui_pids() if tui else set()
            os.write(master, payload)
            wait_closed(owners)
    deadline = time.time() + timeout
    while proc.poll() is None and time.time() < deadline:
        drain(0.1)
    if proc.poll() is None:
        proc.kill()
        os.close(master)
        return -999, out.decode("utf-8", "replace")
    flush()
    os.close(master)
    return proc.returncode, out.decode("utf-8", "replace")

failures = []
def run_pty_tui(*args, **kwargs):
    return run_pty(*args, tui=True, **kwargs)


# Down arrow as a terminal sends it in application-cursor mode, which dialog
# (ncurses keypad mode) switches on: dialog reads the CSI form "\x1b[B" as a
# lone ESC, i.e. Cancel. whiptail accepts both forms.
DOWN = b"\x1bOB"

def check(name, cond, detail=""):
    if cond:
        print(f"ok {name}")
    else:
        print(f"FAIL: {name} :: {detail}", file=sys.stderr)
        failures.append(name)

# 1. Plain PTY tests (always run)
rc, out = run_pty(["bash", "./install.sh", "--plain"], [(0.35, b"9\r")])
check("install.sh --plain PTY quit", rc == 0 and "Installation cancelled." in out, f"rc={rc}")

rc, out = run_pty(["bash", "./install.sh", "--plain"], [(0.35, b"1\r"), (0.35, b"BACK\r"), (0.35, b"7\r"), (0.35, b"b\r"), (0.35, b"9\r")])
check("install.sh --plain PTY custom BACK + configure back + quit",
      rc == 0 and "Back to installer menu" in out and "Installation cancelled." in out, f"rc={rc}")

# --no-ai (marker in a temp XDG_STATE_HOME): the AI preset is not offered, so Quit is 8.
with tempfile.TemporaryDirectory(prefix="tui-noai-") as _st:
    os.makedirs(os.path.join(_st, "dotfiles"))
    open(os.path.join(_st, "dotfiles", "no-ai"), "w").close()
    rc, out = run_pty(["bash", "./install.sh", "--plain"], [(0.35, b"8\r")], env={"XDG_STATE_HOME": _st})
    check("install.sh --plain PTY --no-ai hides the AI preset",
          rc == 0 and "Installation cancelled." in out and "AI & RE stack" not in out and "Minimal shell" in out,
          f"rc={rc}")

rc, out = run_pty(["bash", "provision/scripts/configure.sh", "--plain"], [(0.35, b"3\r")])
check("configure.sh --plain PTY quit", rc == 0 and "configure.sh finished" in out, f"rc={rc}")

rc, out = run_pty(
    ["bash", "desktop/scripts/theme-packs.sh", "--plain", "--dry-run"],
    [(0.3, b"4\r"), (0.3, b"6\r")],
)
check("theme-packs.sh --plain PTY status+quit", rc == 0 and "Installed packs:" in out, f"rc={rc}")

# 2. Real whiptail / dialog PTY tests (whichever binaries exist; Ubuntu CI has both)
for backend in ("whiptail", "dialog"):
    if not shutil.which(backend):
        print(f"SKIP: {backend} not installed")
        continue
    cancel_keys = b"\x1b" if backend == "dialog" else b"\t\t\r"

    rc, out = run_pty_tui(
        ["bash", "-euo", "pipefail", "-c", f"""
source provision/lib/ui-menu.sh
ui_init {backend} "PTY Test" TEST_UI
trap ui_theme_cleanup EXIT
ui_theme_init
DEFAULT_MENU_ITEM=second
m="$(ui_menu 'Pick one' first 'First' second 'Second' third 'Third')"
c="$(ui_checklist 'Boxes' A 'Alpha' on B 'Beta' off C 'Gamma' on)"
ui_msg "Done"
printf 'RES=<%s|%s>\\n' "$m" "$(printf '%s' "$c" | tr '\\n' ',')"
"""],
        [(0.4, b"\r"), (0.4, b"\r"), (0.4, b"\r")],
    )
    check(f"ui-menu.sh {backend} PTY (menu+checklist+msg)",
          rc == 0 and "RES=<second|A,C>" in out, f"rc={rc} tail={out[-250:]!r}")

    rc, out = run_pty_tui(
        ["bash", "-euo", "pipefail", "-c", f"""
source provision/lib/ui-menu.sh
ui_init {backend} "PTY Cancel" TEST_UI
trap ui_theme_cleanup EXIT
ui_theme_init
if ui_menu 'Cancel' a 'Alpha' b 'Beta'; then echo 'UNEXPECTED_OK'; else echo 'CANCELLED_OK'; fi
"""],
        [(0.4, cancel_keys)],
    )
    check(f"ui-menu.sh {backend} PTY cancel", rc == 0 and "CANCELLED_OK" in out, f"rc={rc} tail={out[-250:]!r}")

    rc, out = run_pty_tui(
        ["bash", "./install.sh"],
        [(0.5, cancel_keys)],
        env={"INSTALL_UI": backend},
    )
    check(f"install.sh {backend} PTY quit", rc == 0 and "Installation cancelled." in out, f"rc={rc} tail={out[-250:]!r}")

    # Exercise install.sh menu options in a temp stub repo (custom Cancel, check without sudo, configure handoff).
    with tempfile.TemporaryDirectory(prefix="tui-menu-") as _tmp:
        for _d in ("provision/lib", "provision/scripts", "scripts", "bin"):
            os.makedirs(os.path.join(_tmp, _d), exist_ok=True)
        for _f in ("install.sh", "provision/lib/ui-menu.sh", "provision/lib/progress.sh",
                   "provision/lib/install-steps.sh", "provision/lib/dmi.sh", "provision/lib/no-ai.sh",
                   "provision/scripts/configure.sh"):
            shutil.copy(os.path.join(ROOT, _f), os.path.join(_tmp, _f))
        shutil.copytree(os.path.join(ROOT, "provision/steps"), os.path.join(_tmp, "provision/steps"))
        _ran = os.path.join(_tmp, "ran")
        for _s, _t in (("scripts/check.sh", "check"), ("scripts/validate-configs.sh", "validate")):
            _p = os.path.join(_tmp, _s)
            open(_p, "w").write(f"#!/usr/bin/env bash\necho '{_t}' >> '{_ran}'\n")
            os.chmod(_p, 0o755)
        _sp = os.path.join(_tmp, "bin/sudo")
        open(_sp, "w").write(f"#!/usr/bin/env bash\necho SUDO >> '{_ran}'; exit 99\n")
        os.chmod(_sp, 0o755)
        _env = {"INSTALL_UI": backend, "PATH": f"{_tmp}/bin:{os.environ['PATH']}"}
        # custom (Enter) -> Cancel -> returns to menu -> quit (8 downs + Enter)
        rc, out = run_pty_tui(["bash", os.path.join(_tmp, "install.sh")],
                          [(0.4, b"\r"), (0.4, cancel_keys), (0.4, DOWN*8 + b"\r")], env=_env)
        check(f"install.sh {backend} PTY custom-cancel+quit",
              rc == 0 and "Installation cancelled." in out and not os.path.exists(_ran), f"rc={rc}")
        # custom -> uncheck all 13 default items (zsh, item 8, and configure, item 13, are off)
        # -> "No sections selected." -> Enter -> quit
        _uncheck_all = b"".join((b" " if i not in (7, 12) else b"") + (DOWN if i < 14 else b"") for i in range(15)) + b"\r"
        rc, out = run_pty_tui(["bash", os.path.join(_tmp, "install.sh")],
                          [(0.4, b"\r"), (0.4, _uncheck_all), (0.4, b"\r"), (0.4, DOWN*8 + b"\r")],
                          rows=28, cols=110, env=_env)
        check(f"install.sh {backend} PTY custom-empty+quit",
              rc == 0 and "No sections selected." in out and "Installation cancelled." in out and not os.path.exists(_ran),
              f"rc={rc}")
        # custom -> uncheck the first 12 defaults, leave ONLY check (item 15) -> runs check+validate, no sudo
        _only_check = b"".join((b" " if i not in (7, 12) else b"") + DOWN for i in range(14)) + b"\r"
        rc, out = run_pty_tui(["bash", os.path.join(_tmp, "install.sh")],
                          [(0.4, b"\r"), (0.4, _only_check)], rows=28, cols=110, env=_env)
        _got = open(_ran).read().splitlines() if os.path.exists(_ran) else []
        check(f"install.sh {backend} PTY custom-only-check (no sudo)",
              rc == 0 and _got == ["check", "validate"], f"rc={rc} ran={_got}")
        if os.path.exists(_ran): os.unlink(_ran)
        # check (7 downs + Enter) -> runs check+validate, never calls sudo
        rc, out = run_pty_tui(["bash", os.path.join(_tmp, "install.sh")],
                          [(0.4, DOWN*7 + b"\r")], env=_env)
        _got = open(_ran).read().splitlines() if os.path.exists(_ran) else []
        check(f"install.sh {backend} PTY check (no sudo)",
              rc == 0 and _got == ["check", "validate"], f"rc={rc} ran={_got}")
        if os.path.exists(_ran): os.unlink(_ran)
        # zsh preset (3 downs + Enter) -> selects only the zsh section, which needs sudo
        # (the stub sudo fails, so nothing runs)
        rc, out = run_pty_tui(["bash", os.path.join(_tmp, "install.sh")],
                          [(0.4, DOWN*3 + b"\r")], env=_env)
        _got = open(_ran).read().splitlines() if os.path.exists(_ran) else []
        check(f"install.sh {backend} PTY zsh preset",
              rc == 1 and "Selected sections: zsh" in out and _got == ["SUDO"], f"rc={rc} ran={_got}")
        if os.path.exists(_ran): os.unlink(_ran)
        # configure (6 downs + Enter) -> opens configure.sh -> Back returns to install.sh menu -> Quit
        rc, out = run_pty_tui(["bash", os.path.join(_tmp, "install.sh")],
                          [(0.4, DOWN*6 + b"\r"), (0.5, cancel_keys), (0.5, cancel_keys)], env=_env)
        check(f"install.sh {backend} PTY configure back+quit",
              rc == 0 and "configure.sh finished" in out and "Installation cancelled." in out,
              f"rc={rc} tail={out[-200:]!r}")

    rc, out = run_pty_tui(
        ["bash", "provision/scripts/configure.sh"],
        [(0.5, cancel_keys)],
        env={"CONFIGURE_UI": backend},
    )
    check(f"configure.sh {backend} PTY quit", rc == 0 and "configure.sh finished" in out, f"rc={rc} tail={out[-250:]!r}")

    # Stage A TUI screens + gauge in 80x24 PTY
    scroll_keys = b"\t\r" if backend == "whiptail" else b"\r"
    rc, out = run_pty_tui(
        ["bash", "-euo", "pipefail", "-c", f"""
cd stage-a
APP_TITLE="Stage A PTY"
DIALOG_RC="" TUI_TITLE="" TUI_NEWT="" TUI_DIALOGRC=""
TUI_HINT_MENU="Up/Down" TUI_HINT_RADIO="Space" TUI_HINT_CHECK="Space"
LOGGING=0 T14S_DIED=0
source lib/00-common.sh
source lib/10-ui.sh
source lib/11-ui-theme.sh
source lib/12-ui-screens.sh
source lib/13-ui-progress.sh
LOG="$(mktemp /tmp/stagea-pty.XXXXXX.log)"
trap 'rm -f "$LOG"; cleanup_ui' EXIT
UI={backend}; NONINTERACTIVE=0; TUI_STEPS=11
ui_step 2 "Test"
write_dialogrc
ui_info "Short info"
big=$(printf 'line %02d\\n' $(seq 1 30))
ui_info "$big"
yes_rc=0; ui_yesno "Yes?" yes || yes_rc=$?
no_rc=0; ui_yesno "Erase?" no erase || no_rc=$?
inp=$(ui_input "Host" "archbox")
m=$(ui_menu "Pick" a "Alpha" b "Beta")
chk=$(ui_checklist "Extras" x "X" on y "Y" off)
run_gauge "Gauge" 0 100 bash -c 'echo "::STAGE 1/1::Done"; sleep 0.1'
printf 'SA=<%d|%d|%s|%s|%s>\\n' "$yes_rc" "$no_rc" "$inp" "$m" "$(printf '%s' "$chk" | tr '\\n' ',')"
"""],
        [
            (0.60, b"\r"),          # ui_info (allow startup + sourcing 5 libs)
            (0.35, scroll_keys),    # overflowing ui_info
            (0.35, b"\r"),          # ui_yesno yes -> 0
            (0.35, b"\r"),          # ui_yesno no (defaultno) -> 1
            (0.35, b"\r"),          # ui_input default
            (0.35, DOWN + b"\r"),    # ui_menu Down -> b
            (0.35, b"\r"),          # ui_checklist default x
        ],
        rows=24, cols=80,
    )
    check(f"stage-a TUI {backend} PTY 80x24 (screens+scrolltext+gauge)",
          rc == 0 and "SA=<0|1|archbox|b|x>" in out, f"rc={rc} tail={out[-300:]!r}")

    # Stage A Back/Previous + 13-line --fullbuttons overflow check in 80x24 PTY
    input_back = b"\x1b" if backend == "dialog" else b"\t\t\r"
    rc, out = run_pty_tui(
        ["bash", "-euo", "pipefail", "-c", f"""
cd stage-a
APP_TITLE="Stage A Back PTY"
DIALOG_RC="" TUI_TITLE="" TUI_NEWT="" TUI_DIALOGRC=""
TUI_HINT_MENU="Up/Down" TUI_HINT_RADIO="Space" TUI_HINT_CHECK="Space"
LOGGING=0 T14S_DIED=0 T14S_RC_BACK=10 WIZARD_CAN_BACK=1
source lib/00-common.sh
source lib/10-ui.sh
source lib/11-ui-theme.sh
source lib/12-ui-screens.sh
LOG="$(mktemp /tmp/stagea-back-pty.XXXXXX.log)"
trap 'rm -f "$LOG"; cleanup_ui' EXIT
UI={backend}; NONINTERACTIVE=0; TUI_STEPS=11
ui_step 3 "BackTest"
write_dialogrc
# 13-line body: whiptail --fullbuttons needs scrolltext so L13 is not clipped
body13=$(printf 'L%02d\\n' $(seq 1 13))
ui_info "$body13"
m_rc=0; ui_menu "Pick" a "Alpha" >/dev/null || m_rc=$?
i_rc=0; ui_input "Host" "archbox" >/dev/null || i_rc=$?
printf 'SA_BACK=<%d|%d>\\n' "$m_rc" "$i_rc"
"""],
        [
            (0.60, scroll_keys),        # 13-line ui_info (scrolltext on whiptail)
            (0.35, DOWN + b"\r"),        # ui_menu Down -> back row -> rc=10
            (0.35, input_back),         # ui_input Back button -> rc=10
        ],
        rows=24, cols=80,
    )
    check(f"stage-a TUI {backend} PTY 80x24 (Back+13L msg)",
          rc == 0 and "SA_BACK=<10|10>" in out, f"rc={rc} tail={out[-300:]!r}")

shutil.rmtree(STATE_HOME, ignore_errors=True)
sys.exit(1 if failures else 0)
PY

echo "PASS: tui-pty.test.sh"
