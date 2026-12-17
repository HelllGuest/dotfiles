.PHONY: help ci ci-arch lint lint-docs chameleon-validate chameleon-refresh fmt fmt-check test test-stage-a test-fmt-stable terminals-check themes-check check check-all drift fix \
	update update-full themes themes-gui uninstall uninstall-dry \
	vm-a vm-b vm-desktop vm-dual vm-clean \
	snapshot rollback backup restore secrets-init secrets-unlock privacy-guard privacy-clean

SHELL := /usr/bin/env bash
.SHELLFLAGS := -euo pipefail -c

help: ## Show available targets
	@awk -F ':.*## ' '/^[a-zA-Z0-9_-]+:.*## / { printf "  %-16s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

ci: lint fmt-check test test-stage-a test-fmt-stable lint-docs ## Run local CI (mirrors the ci.yml check job; arch-container job: make ci-arch; fmt base is FMT_BASE, CI uses the push/PR base)
	@rc=0; git grep -nIE \
		-e '-----BEGIN (RSA|EC|OPENSSH|DSA|PGP) PRIVATE KEY-----|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,}|sk-ant-[A-Za-z0-9-]{20,}|sk-[A-Za-z0-9]{32,}' \
		-- ':!.github/workflows/ci.yml' ':!Makefile' || rc=$$?; \
		if [[ $$rc -ne 1 ]]; then echo "FAIL: secret scan exited $$rc" >&2; exit 1; fi
	@diff -u all_stow_files.txt <(bash scripts/list-stow-files.sh)
	@! grep -Eiq 'Cache|/CacheStorage/|lazy-lock\.json' all_stow_files.txt
	@if command -v desktop-file-validate >/dev/null 2>&1; then \
		desktop-file-validate stow/applications/.local/share/applications/*.desktop; \
	fi
	@echo "PASS: make ci"

CONTAINER ?= $(shell command -v podman || command -v docker)

ci-arch: ## Run the ci.yml arch-container smoke test locally (podman or docker; CONTAINER=...)
	@[[ -n "$(CONTAINER)" ]] || { echo "FAIL: podman or docker required (or set CONTAINER=...)" >&2; exit 1; }
	@"$(CONTAINER)" run --rm -v "$(CURDIR):/src:ro" archlinux:latest bash /src/scripts/ci-arch-smoke.sh /src

lint: ## Run bash -n and ShellCheck on all scripts
	@while IFS= read -r -d '' f; do bash -n "$$f"; done < <(find scripts system ai desktop security provision builds labs -type f -name '*.sh' -print0)
	@bash -n install.sh stow-only.sh uninstall.sh t14s-arch-install/install.sh
	@while IFS= read -r -d '' f; do bash -n "$$f"; done < <(find profiles -type f -name '*.sh' -print0 2>/dev/null || true)
	@shellcheck -x -S warning -s bash \
		install.sh stow-only.sh uninstall.sh t14s-arch-install/install.sh \
		scripts/*.sh scripts/check.d/*.sh \
		provision/scripts/*.sh provision/lib/*.sh provision/steps/*.sh \
		system/scripts/*.sh \
		ai/scripts/*.sh ai/lib/*.sh \
		desktop/scripts/*.sh desktop/lib/*.sh \
		security/scripts/*.sh security/lib/*.sh \
		builds/scripts/*.sh \
		profiles/*.sh labs/*/*.sh \
		ai/rules/install.sh ai/rules/bin/agentsync ai/rules/lib/*.sh \
		ai/rules/git-hooks/* stow/git/.config/git/templates/hooks/* \
		tests/*.bats tests/*.test.sh

lint-docs: ## Run markdownlint on all repository markdown docs
	@bash scripts/lint-docs.sh

chameleon-validate: ## Check Chameleon import files against the pinned XPI's validator rules (offline)
	@bash security/scripts/chameleon-validate.sh

chameleon-refresh: ## After a Chameleon pin bump: download the XPI, re-extract validator-rules.json, validate
	@bash security/scripts/chameleon-validate.sh --refresh

FMT_BASE ?= origin/main

fmt: ## shfmt shell scripts changed vs FMT_BASE (origin/main); style in .editorconfig
	@bash scripts/fmt.sh $(FMT_BASE)

fmt-check: ## Fail if shell scripts changed vs FMT_BASE (origin/main) are unformatted
	@bash scripts/fmt.sh --check $(FMT_BASE)

test: ## Run all dotfiles unit tests (tests/*.test.sh, then tests/*.bats)
	@failed=(); \
	for t in tests/*.test.sh; do \
		bash "$$t" || failed+=("$$t"); \
	done; \
	if ! command -v bats >/dev/null 2>&1; then \
		echo "FAIL: bats is not installed (pacman -S bats); tests/*.bats did not run" >&2; \
		failed+=("tests/*.bats"); \
	elif ! bats tests/; then \
		failed+=("tests/*.bats"); \
	fi; \
	if (( $${#failed[@]} )); then \
		printf 'FAILED (%d): %s\n' "$${#failed[@]}" "$${failed[*]}" >&2; \
		exit 1; \
	fi

test-fmt-stable: ## Run tests on a fully shfmt-formatted copy, sandboxed (catches layout-dependent tests)
	@bash scripts/test-fmt-stable.sh

test-stage-a: ## Run Stage A (stage-a/) tests and ShellCheck
	@cd stage-a && \
		bash tests/host-check.test.sh && \
		bash tests/smoke.test.sh && \
		shellcheck -S warning -e SC2015,SC2086,SC2162,SC2034 install.sh && \
		shellcheck -S warning -e SC2015,SC2086,SC2162,SC2034,SC1090,SC1091,SC2154 lib/*.sh lib/steps/*.sh lib/chroot/*.sh && \
		shellcheck -S warning tests/lib/*.sh tests/host-check.sh tests/host-check.test.sh tests/vm-run.sh tests/vm-bootstrap.sh tests/vm-dual-bootstrap.sh

terminals-check: ## Validate the shared terminal baseline
	@bash scripts/terminals-check.sh

themes-check: ## Verify generated rice themes match themes/*.toml
	@python3 scripts/gen-themes.py --check

check: ## Run Stage B health check (scripts/check.sh --post)
	@bash scripts/check.sh --post

check-all: ## Run Stage A + Stage B health checks
	@bash scripts/check.sh --all

drift: ## Check package and stow symlink drift
	@bash scripts/check.sh --drift

fix: ## Run safe idempotent fixes then re-check
	@bash scripts/check.sh --fix

update: ## Run standard post-update maintenance
	@bash provision/scripts/post-update.sh

update-full: ## Run full system + AI skills + health check update
	@bash provision/scripts/post-update.sh --full

themes: ## Open GNOME theme packs manager (TUI/plain)
	@bash desktop/scripts/theme-packs.sh

themes-gui: ## Open GNOME theme packs manager (zenity GUI)
	@bash desktop/scripts/theme-packs.sh --gui

uninstall-dry: ## Preview user-level uninstall without modifying files
	@bash ./uninstall.sh --dry-run

uninstall: ## Uninstall user-level dotfiles (units, stow, AI symlinks)
	@bash ./uninstall.sh

vm-a: ## Run bare-disk Stage A VM install (ISO=... FRESH=1)
	@bash stage-a/tests/vm-run.sh

vm-b: ## Run Stage B VM install on qcow2 overlay (preserves Stage A disk)
	@bash provision/scripts/vm-stageb-run.sh

vm-desktop: ## Run full GNOME desktop Stage A VM install (T14S_VM_DESKTOP=Y)
	@T14S_VM_DESKTOP=Y FRESH=1 bash stage-a/tests/vm-run.sh

vm-dual: ## Run dual-boot reinstall Stage A VM rehearsal
	@VM_BOOTSTRAP=tests/vm-dual-bootstrap.sh FRESH=1 bash stage-a/tests/vm-run.sh

vm-clean: ## Remove ~/arch-vmtest VM images and logs
	@rm -rf "$${WORK:-$$HOME/arch-vmtest}"
	@echo "Cleaned $${WORK:-$$HOME/arch-vmtest}"

snapshot: ## Create Snapper root snapshot + check sbctl (DESC=...)
	@bash system/scripts/snapshot.sh create $${DESC:+"$$DESC"}

rollback: ## Preview or run Snapper rollback (ID=... APPLY=1)
	@bash system/scripts/snapshot.sh rollback "$${ID:?set ID=<snapshot-number>}" $$([ "$${APPLY:-0}" = 1 ] && echo --apply)

backup: ## Encrypt personal state (~/.ssh, ~/.gnupg, secrets, *.local) to archive (OUT=...)
	@bash security/scripts/personal-backup.sh backup $${OUT:+"$$OUT"}

privacy-guard: ## Show local traces privacy-guard would remove
	@bash security/scripts/privacy-guard.sh status

privacy-clean: ## Remove shell history, recents, thumbnails, Trash, user journal (PRIVACY_ARGS=...)
	@bash security/scripts/privacy-guard.sh clean $${PRIVACY_ARGS:-}

restore: ## Preview or restore encrypted personal backup (ARCHIVE=... FORCE=1 DRY=1)
	@bash security/scripts/personal-backup.sh restore "$${ARCHIVE:?set ARCHIVE=/path/to/backup}" \
		$$([ "$${DRY:-0}" = 1 ] && echo --dry-run) $$([ "$${FORCE:-0}" = 1 ] && echo --force)

secrets-init: ## Initialize encrypted local machine overrides (~/.config/dotfiles/local.env)
	@bash security/scripts/secrets-bootstrap.sh init

secrets-unlock: ## Decrypt local machine overrides to ~/.config/dotfiles/local.env
	@bash security/scripts/secrets-bootstrap.sh unlock
