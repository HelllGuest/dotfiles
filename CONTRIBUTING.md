# Contributing to Dotfiles

Guidelines and invariants for keeping this repository reproducible and CI-green.

## Workflow

1. Create a focused branch (one concern per commit when possible).
2. Run `make ci` and `bash scripts/check.sh` before committing (`--stage-a`, `--all`, `--drift`, `--fix`).
3. Keep docs accurate (prefer one canonical howto in `README.md`; link from other docs rather than forking).
4. Add a concise entry under `[Unreleased]` in `CHANGELOG.md`.

## Repository Invariants

### Shell & Stow (`stow/`, `system/`)

* **Shared shell settings** live in `stow/zsh/.shell-{exports,aliases,functions,git}` (never reintroduce `.zsh-aliases`/`.zsh-exports`). Guard zsh-only code with `[[ -n "$ZSH_VERSION" ]]`.
* **`fzf`:** do not add `copy-selection` to `FZF_DEFAULT_OPTS` (unsupported in fzf 0.72).
* **`DOCKER_HOST`:** set in `.shell-exports` only when `podman.socket` exists.
* **Headroom wrappers** (`hr-claude`, `hr-cursor`, `hr-opencode`, `hr-agy`, `hr-proxy`) live in `.shell-functions` — do not alias those names in `.shell-aliases`. Never place RTK inside `~/.headroom/bin`.
* **x86-64-v3:** keep `zz-x86-64-v3.conf` at v3 (never v4; target ThinkPads lack AVX-512).
* **`stow/` vs `system/`:** stow only `$HOME` packages (`stow -R -d stow -t "$HOME" <pkg>`). Root-owned `/etc` files live under `system/` and are installed by `system/scripts/system-setup.sh` (never symlink `/etc` into `$HOME`).
* **Rice palettes:** edit `themes/*.toml` and run `python3 scripts/gen-themes.py`. Do not hand-edit generated theme files; `make themes-check` enforces this. `rice-theme` reads the generated `stow/zsh/.rice-colors`.
* **`~/.local/bin` stays real:** installed tools (`pipx`, `cursor-agent`, …) live there, so `scripts/ensure-local-bin.sh` runs before every stow and turns a folded `stow/*/.local/bin` back into a real directory. It stages untracked tools, keeps every original until the link swap succeeds, resumes from `~/.local/bin.dotfiles-migrate` after an interruption, and prunes a package copy only when the real directory holds a separate file or folder. A stow-linked uncommitted package file is never deleted. Do not add tool binaries to `stow/*/.local/bin`; only tracked wrappers (for example `stow/contour/.local/bin/contour`) belong there.
* **Stow inventory:** regenerate after adding/removing tracked files under `stow/` (index-only — never bare `find stow`):
  ```bash
  git add stow/…
  bash scripts/list-stow-files.sh > all_stow_files.txt
  ```

### Install Order & Profiles (`install.sh`, `profiles/`, `packages/`)

* **`install.sh` rejects root (`EUID == 0`).** Never document `sudo ./install.sh`.
* **Order:** `packages/pacman.txt` installs **before** `provision/scripts/apply-profile.sh` (NVIDIA/Optimus packages must exist before `thinkpad-p15.sh` runs); `system-setup.sh` runs **before** `install-aur.sh` (makepkg v3); `sync-agent-skills.sh` runs **before** `headroom-setup.sh` (agent dirs must exist).
* **Profile selection:** `profiles/$(hostname).sh` if present, else `provision/scripts/detect-profile.sh` (`thinkpad-p15`, `thinkpad-t14s`, or `laptop`). Machine profiles own `/etc/kernel/cmdline` and rebuild UKIs via `mkinitcpio -P` (signed by sbctl's hook).
* **Steps:** `install.sh` parses options, runs the menu and sudo keepalive, then sources `provision/steps/NN-*.sh` in numeric order into the same shell (shared globals and cwd; repo root). Each step gates itself with `section_on`. Step helpers and run state (`INSTALL_FAILED`, `run_step`, `need_cmd`, `advance_progress`) live in `provision/lib/install-steps.sh`; the progress total is `count_progress_steps` over the selected sections' steps, so a progress site must be a line starting with `run_step "` or `advance_progress "`, and each step gates on one top-level `if section_on <section>` line; extra sections join it with `|| section_on …` / `|| section_picked …` (`tests/progress.test.sh`). An opt-in section that a full run leaves out (`zsh`) gates on `section_picked`. A branch that opts out of a `run_step` without a failure (`SKIP_*=1`, already done) calls `skip_progress "<same label>"` so a clean run ends at N/N; failure branches use `fail_step` / `need_cmd`. Call scripts directly, without `[ -f … ]` guards: a missing script must fail its `run_step`, not skip. A step file that fails `bash -n` is recorded as a failure and skipped; a missing `provision/steps/` aborts. Anything that installs, links, configures or syncs AI tooling outside the `ai` section must check `no_ai` (`provision/lib/no-ai.sh`; `./install.sh --no-ai`) and stand down, and AI-only stow or AUR packages belong in its `NO_AI_STOW_PACKAGES` / `NO_AI_AUR_PACKAGES` (`tests/no-ai.bats`). `stow/zsh/.shell-exports` repeats the `no_ai` rule (shells cannot source the repo): change both together. Tests that run `install.sh`, `check.sh` or the package lists against the real home pin `NO_AI` or point `XDG_STATE_HOME` at a temp dir, so the host's choice never changes their result.
* **No silent skips:** wrap steps in `run_step` and prerequisites in `need_cmd` (no `|| echo "…skipped"` / `|| true`). Package batches use `install_pkgs` from `provision/lib/pkg-lists.sh` (`-Syu`, per-package retry, final missing check); do not hand-roll `pacman -S … || true`.
* Text assertions about Stage B read `stageb_source` (`tests/lib/stageb.sh`: `install.sh` with the lib and steps inlined in run order), so they hold whichever file a line lives in. Behavior tests source `install-steps.sh` plus a single step.
* **Stage A:** canonical code lives only in `stage-a/` (`scripts/arch-install*.sh` and `t14s-arch-install/install.sh` are thin handoffs/shims; do not duplicate installer logic).
* **Packages & pins:** keep `pacman.txt`, `aur.txt`, `flatpak.txt`, and `browsers.txt` aligned with dependent configs. When bumping pinned tools/images (`install-photogimp.sh`, `install-foxcage.sh`, `install-ponytail.sh`, `fetch-gnome-extensions.sh`, `kali-disposable.sh`), update URL/tag + SHA-256 + matching tests together.

### GNOME & Security (`desktop/`, `security/`)

* **Theme & dconf:** stock Adwaita via `desktop/scripts/theme-setup.sh`, which keeps the theme keys while a `theme-packs.sh` pack is installed (state in `~/.local/share/dotfiles/theme-packs/.installed/`; `--force` resets anyway). Do not add `gtk-theme`/`icon-theme`/`cursor-theme`/`user-theme`/`blur-my-shell` keys to `desktop/gnome/dconf/user.conf` (`backup-gsettings.sh` strips them and re-asserts enforced privacy keys; `tests/theme.bats` checks this). Keep `gnome-session-setup.sh` free of `stow --adopt`.
* **GDM:** `/etc/dconf/profile/gdm` belongs to `gdm-setup.sh` (`system-db:gdm`). Login-screen tools add keyfiles to `/etc/dconf/db/gdm.d/` instead of replacing it: `wallpaper.sh` (`50-wallpaper` + locks, `40-gse-gdm`) installs gse-gdm-extension itself, patched, and theme-packs' `gse-gdm` goes through it (never upstream's `install.sh`). Pin bumps: `desktop/lib/gse-gdm.sh` plus `tests/wallpaper.bats`; the patch refuses an `extension.js` whose anchor line changed.
* **Input:** keep stock GNOME touchpad/mouse/keyboard defaults (`reset-input-defaults.sh`).
* **Location / VPN:** `vpn-location-sync.sh` runs as root via `pkexec`/NM dispatcher and reads only `/usr/local/share/vpn-location-sync/home.geolocation` (never user-writable repo paths). Re-run `security/scripts/location-setup.sh` after changes.
* **Browser policies:** edit `security/browsers/policies/chromium-base.json` plus brand overlays (`chrome-extra.json`, `brave-extra.json`), validating key names against upstream policy schemas.

## Scripts, Helpers & Tests

* Every `.sh` script must be executable (`chmod +x`), avoid hardcoded usernames, and pass `bash -n` + `ShellCheck -x -S warning -s bash` (`make lint`).
* Shell style lives in `.editorconfig` (2-space, `shfmt -ci -bn`) and is enforced only on changed files: `make fmt` / `make fmt-check` compare against `FMT_BASE` (default `origin/main`), CI against the pushed or PR base commit, and the `pre-commit` hook checks the staged content (shfmt + ShellCheck, skipping ShellCheck for `stage-a/`). Only tracked files are formatted (`git add` a new script first). Older files convert as they are touched: expect a whole-file reformat the first time you edit one, and editors that honor `.editorconfig` will indent 2 spaces even inside a not-yet-converted 4-space file. The shfmt version is pinned in `.shfmt-version` (CI downloads exactly that release and verifies its SHA-256; a different local version warns). List formatting-only commits in `.git-blame-ignore-revs`.
* Run tests via `make test` (`tests/*.test.sh`, then `bats tests/`; needs `bats`), `make test-stage-a` (`stage-a/tests/`), `make test-fmt-stable`, and `bash scripts/lint-docs.sh` (all run in CI via `make ci`). `make ci-arch` runs the CI Arch-container smoke test (`scripts/ci-arch-smoke.sh`) in podman or docker. CI pins ShellCheck and bats-core (version + SHA-256 / commit in `.github/workflows/ci.yml`), like shfmt; keep local versions close.
* Tests must not depend on source layout: `make test-fmt-stable` reruns them on a fully shfmt-formatted copy inside a bubblewrap sandbox (read-only host, no network). Slice source with `stage-a/tests/lib/extract.sh` (`extract_range`, `extract_if_block`), which prints nothing when the block's end is missing, so a test that executes a slice can never run on to the rest of an installer.
* **New tests are bats files** (`tests/NAME.bats`, see `tests/bootvine.bats`): one `@test` per behavior, stubs built in `setup`, scratch files under `$BATS_TEST_TMPDIR` (removed by bats). Show captured output on failure with `run …; echo "$output"` before the assertions. Legacy `tests/*.test.sh` files move over one at a time, each replacing its old file in the same change.
* Tests that set a fake `HOME` must also `unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME`; scripts resolve those first and would otherwise write into the real `~/.config`.
* **Known ShellCheck 0.12 cleanup:** 0.12 flags ~74 existing `cmd | grep -q` sites under `pipefail` (SC2337; e.g. `provision/scripts/detect-profile.sh:23`, `provision/scripts/configure.sh:53`, `labs/scripts/kali-disposable.sh`) and 5 `cp -r` sites (SC2336). ShellCheck stays at Arch's 0.11 until those are cleaned: when touching one, read the whole input (`grep ... <<<"$var"` / drop `-q` with a redirected pipe) and do not add new `| grep -q` under `pipefail`.
* **Health checks:** `scripts/check.sh` sources `scripts/check.d/NN-area.sh` in numeric order. Add new checks as numbered files using `✓`, `check_fail`, and `○`.
* **Shared libraries (source, do not copy):**
  * `provision/lib/`: `dmi.sh`, `install-steps.sh`, `no-ai.sh`, `pkg-lists.sh` (package lists + `install_pkgs`), `progress.sh`, `rust-toolchain.sh`, `skel.sh`, `stage-a-handoff.sh`, `ui-menu.sh`, `vm-common.sh`
  * `system/templates/`: ThinkPad charge threshold templates
  * `ai/lib/`: `agent-skills.sh`, `jdk.sh`, `mcp_merge.py`, `npm.sh` (+ `ai/rules/lib/vscode-settings-merge.sh` for JSON telemetry merges)
  * `desktop/lib/`: `input.sh`, `pinned-git.sh` (commit-pinned shallow checkout), `gse-gdm.sh` (gse-gdm-extension URL/pin/UUID)
  * `security/lib/`: `browsers.sh`, `telemetry.sh`, `lab-malware-zone.sh`
  * `labs/lib/`: `lab-workdir.sh`

### Subsystem Script Map

| Subsystem | Path | Key entrypoints |
|-----------|------|-----------------|
| Orchestration | root & `provision/` | `install.sh` (+ `provision/steps/NN-*.sh`), `stow-only.sh`, `uninstall.sh`, `provision/scripts/{configure,apply-profile,detect-profile,install-flatpaks,install-aur,bootstrap-aur,install-fonts,install-photogimp,install-foxcage,install-re-extras,post-update,p15-dotfiles-preflight,arch-install-vmtest,vm-stageb-run,vm-stageb-guest,vm-stageb-wallpaper}.sh` |
| System | `system/` | `system/scripts/{system-setup,zram-setup,tmp-to-disk,fingerprint-setup,rebuild-v3,thinkpad-charge-thresholds,thinkpad-health,snapshot}.sh` |
| AI tooling | `ai/` | `ai/scripts/{sync-agent-skills,headroom-setup,install-headroom,install-rtk,ai-stack-setup,ollama-setup,agent-run,install-coding-agents,install-caveman,install-ponytail,install-android-ui-skills,install-ecosystem-skills,install-re-skills,install-rea,install-ghidra-cli,install-obscura,install-bla}.sh` + `ai/rules/` |
| Desktop | `desktop/` | `desktop/scripts/{gnome-session-setup,filter-dock-favorites,gnome-console-setup,install-extensions,fetch-gnome-extensions,install-dash2dock,rice-setup,theme-setup,theme-packs,gdm-setup,backup-gsettings,restore-gsettings,reset-input-defaults,cleanup-input-overrides,git-setup,nvim-setup,wallpaper}.sh` |
| Security | `security/` | `security/scripts/{privacy-hardener,browser-hardening,firewalld-lab-zones,firewalld-tailscale,location-setup,vpn-location-sync,proton-connectivity-check,proton-seed-serverlist,network-dns-setup,dnscrypt-setup,usbguard-setup,ops-hygiene,privacy-guard,secrets-bootstrap,personal-backup}.sh` |
| Labs & VMs | `labs/` | `labs/scripts/{labs-setup,lab-detonate,lab-mcp,kali-disposable,kali-lan-host-prep}.sh` |
| Local builds | `builds/` | `builds/scripts/build-st.sh` |
| Diagnostics & Stage A | `scripts/`, `stage-a/` | `scripts/{check,drift,validate-configs,lint-docs,ci-arch-smoke,fmt,test-fmt-stable,terminals-check,ensure-local-bin,list-stow-files,minimal-stow,arch-install*}.sh`, `scripts/gen-themes.py`, `scripts/rice-theme`, `scripts/check.d/*.sh`, `stage-a/` |

## Commit Messages & License

Use [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `refactor:`, `chore:`). Contributions are licensed under MIT.
