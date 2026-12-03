#!/usr/bin/env bats
# Offline tests for system/scripts/snapshot.sh (stub snapper/sbctl/sudo) and
# security/scripts/personal-backup.sh (real openssl round-trip, stub age).

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SNAP="$ROOT/system/scripts/snapshot.sh"
  BKP="$ROOT/security/scripts/personal-backup.sh"
  T="$BATS_TEST_TMPDIR"
  export DOTFILES_SECRETS_PASS=unit-test-pass-123
  H1="$T/home1"
  H2="$T/home2"
  ARCH="$T/out/personal.tar.gz.enc"
}

# Stub snapper/sbctl log to $T/snap.log; sudo just runs the command.
setup_snapper() {
  mkdir -p "$T/bin"
  : >"$T/snap.log"
  cat >"$T/bin/sudo" <<'EOF'
#!/usr/bin/env bash
[[ ${1:-} == -n ]] && shift
[[ ${1:-} == true ]] && exit 0
exec "$@"
EOF
  cat >"$T/bin/snapper" <<EOF
#!/usr/bin/env bash
echo "snapper \$*" >>"$T/snap.log"
case " \$* " in
  *" create "*) echo "42" ;;
  *" list "*) echo "42 | 2026-11-26 | test-snap" ;;
esac
EOF
  cat >"$T/bin/sbctl" <<EOF
#!/usr/bin/env bash
echo "sbctl \$*" >>"$T/snap.log"
[[ \$1 == status ]] && echo "Installed: ✓ sbctl is installed"
exit 0
EOF
  chmod +x "$T/bin/"*
}
snapshot() { PATH="$T/bin:$PATH" bash "$SNAP" "$@" 2>&1; }

# A home with personal files, backed up to $ARCH (OpenSSL backend).
backup_home1() {
  mkdir -p "$H1/.ssh" "$H1/.config/dotfiles" "$H2"
  printf 'ssh-ed25519 TESTKEY\n' >"$H1/.ssh/id_ed25519.pub"
  printf 'GIT_USER_NAME=test\n' >"$H1/.config/dotfiles/local.env"
  printf 'export FOO=bar\n' >"$H1/.zshrc.local"
  HOME="$H1" DOTFILES_FORCE_OPENSSL=1 bash "$BKP" backup "$ARCH" >/dev/null
}
restore_to_home2() { HOME="$H2" bash "$BKP" restore "$@" 2>&1; }

@test "scripts are executable and parse" {
  [[ -x $SNAP && -x $BKP ]]
  bash -n "$SNAP"
  bash -n "$BKP"
}

@test "snapshot create records the id and verifies Secure Boot signatures" {
  setup_snapper
  run snapshot create before-upgrade
  echo "$output"
  [[ $status -eq 0 && $output == *'snapshot #42'* ]]
  grep -q 'snapper -c root create' "$T/snap.log"
  grep -q 'sbctl verify' "$T/snap.log"
}

@test "snapshot status lists snapshots" {
  setup_snapper
  run snapshot status
  [[ $status -eq 0 && $output == *test-snap* ]]
}

@test "rollback is a dry run by default" {
  setup_snapper
  run snapshot rollback 42
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $'\n'$output == *$'\n[dry-run] sudo snapper -c root rollback 42'* ]]
  [[ ! -s $T/snap.log ]]
}

@test "rollback rejects a non-numeric id" {
  setup_snapper
  run snapshot rollback abc
  [[ $status -ne 0 ]]
}

@test "rollback --apply calls snapper rollback" {
  setup_snapper
  run snapshot rollback 42 --apply
  [[ $status -eq 0 ]]
  grep -q 'snapper -c root rollback 42' "$T/snap.log"
}

@test "backup writes a 0600 archive that verify lists" {
  backup_home1
  [[ $(stat -c %a "$ARCH") == 600 ]]
  run env HOME="$H1" bash "$BKP" verify "$ARCH"
  echo "$output"
  [[ $status -eq 0 && $output == *.ssh/id_ed25519.pub* && $output == *.zshrc.local* ]]
}

@test "restore --dry-run writes nothing" {
  backup_home1
  run restore_to_home2 "$ARCH" --dry-run
  echo "$output"
  [[ $status -eq 0 && $'\n'$output == *$'\n[dry-run] would restore'* ]]
  [[ ! -e $H2/.zshrc.local ]]
}

@test "restore into a clean home restores files, local.env 0600" {
  backup_home1
  restore_to_home2 "$ARCH" >/dev/null
  cmp -s "$H1/.ssh/id_ed25519.pub" "$H2/.ssh/id_ed25519.pub"
  cmp -s "$H1/.config/dotfiles/local.env" "$H2/.config/dotfiles/local.env"
  [[ $(stat -c %a "$H2/.config/dotfiles/local.env") == 600 ]]
}

@test "restore without --force refuses to overwrite existing files" {
  backup_home1
  restore_to_home2 "$ARCH" >/dev/null
  printf 'MODIFIED\n' >"$H2/.zshrc.local"
  run restore_to_home2 "$ARCH"
  [[ $status -ne 0 ]]
  grep -qx MODIFIED "$H2/.zshrc.local"
}

@test "restore --force overwrites, keeps .config/secrets 0700, allows foo..bar names" {
  mkdir -p "$H1/.config/secrets"
  printf 'tok=1\n' >"$H1/.config/secrets/foo..bar"
  backup_home1
  mkdir -p "$H2"
  printf 'MODIFIED\n' >"$H2/.zshrc.local"
  restore_to_home2 "$ARCH" --force >/dev/null
  cmp -s "$H1/.zshrc.local" "$H2/.zshrc.local"
  cmp -s "$H1/.config/secrets/foo..bar" "$H2/.config/secrets/foo..bar"
  [[ $(stat -c %a "$H2/.config/secrets") == 700 ]]
}

# evil_archive TARGET: an encrypted archive holding .ssh/escape -> TARGET.
evil_archive() {
  python3 - "$T/evil.tar.gz" "$1" <<'PY'
import sys, tarfile
with tarfile.open(sys.argv[1], "w:gz") as tf:
    ti = tarfile.TarInfo(".ssh/escape")
    ti.type = tarfile.SYMTYPE
    ti.linkname = sys.argv[2]
    tf.addfile(ti)
PY
  openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt -pass env:DOTFILES_SECRETS_PASS \
    -in "$T/evil.tar.gz" -out "$T/evil.enc"
}

@test "restore rejects a symlink to an absolute path" {
  mkdir -p "$H2"
  evil_archive /etc/passwd
  run restore_to_home2 "$T/evil.enc" --force
  echo "$output"
  [[ $status -ne 0 ]]
  [[ ! -L $H2/.ssh/escape ]]
}

@test "restore rejects a relative symlink escaping HOME" {
  mkdir -p "$H2"
  evil_archive ../../etc/passwd
  run restore_to_home2 "$T/evil.enc" --force
  echo "$output"
  [[ $status -ne 0 ]]
  [[ ! -L $H2/.ssh/escape ]]
}

@test "the age backend is detected by header, not file extension" {
  mkdir -p "$T/age-bin" "$H1"
  cat >"$T/age-bin/age" <<'STUB'
#!/usr/bin/env bash
mode=enc out="" src=""
while (($#)); do
  case $1 in
    -d) mode=dec; shift ;;
    -r|-i) shift 2 ;;
    -p) shift ;;
    -o) out=$2; shift 2 ;;
    *) src=$1; shift ;;
  esac
done
if [[ $mode == enc ]]; then
  { printf 'age-encryption.org/v1\n'; cat "$src"; } >"$out"
else
  tail -n +2 "$src" >"$out"
fi
STUB
  chmod +x "$T/age-bin/age"
  printf 'export FOO=bar\n' >"$H1/.zshrc.local"
  HOME="$H1" PATH="$T/age-bin:$PATH" DOTFILES_AGE_RECIPIENT=age1stub \
    bash "$BKP" backup "$T/out/custom-backup.bin" >/dev/null
  head -c 21 "$T/out/custom-backup.bin" | grep -q age-encryption.org
  HOME="$H1" PATH="$T/age-bin:$PATH" DOTFILES_AGE_IDENTITY="$T/key" \
    bash "$BKP" verify "$T/out/custom-backup.bin" >/dev/null
}
