#!/usr/bin/env python3
"""mcp_merge.py — merge or patch an MCP server in per-user JSON configs.

Used by install-obscura.sh, install-bla.sh, install-rea.sh and
headroom-setup.sh so the config shapes stay identical.

Merge (default): write NAME into `mcpServers` (Claude/Cursor/Gemini/VSCodium)
and optionally OpenCode's `mcp` object. A new entry replaces an older one.

Update (`--update-existing`): walk every configured file, find objects keyed
NAME, and refresh their env (and command/args unless `--env-only`).
"""

import argparse
import json
import sys
from pathlib import Path


def load(path: Path, create: bool, strict: bool = False) -> dict | None:
    if not path.is_file():
        if not create:
            return None
        return {}
    try:
        data = json.loads(path.read_text())
    except json.JSONDecodeError as exc:
        if strict:
            raise SystemExit(f"bad json {path}: {exc}") from exc
        print(f"skip bad json {path}: {exc}", file=sys.stderr)
        return None
    if not isinstance(data, dict):
        if strict:
            raise SystemExit(f"bad json {path}: top level is not an object")
        return None
    return data


def write(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n")
    print(f"wrote {path}")


def standard_paths(home: Path, include_claude: bool) -> list[Path]:
    paths: list[Path] = []
    if include_claude and ((home / ".claude").is_dir() or (home / ".claude.json").is_file()):
        paths.append(home / ".claude.json")
    for path, marker in [
        (home / ".cursor/mcp.json", home / ".cursor"),
        (home / ".gemini/settings.json", home / ".gemini"),
        (home / ".gemini/config/mcp_config.json", home / ".gemini/config"),
    ]:
        if path.is_file() or marker.is_dir():
            paths.append(path)
    return paths


def merge_standard(path: Path, name: str, args: argparse.Namespace, env: dict[str, str], create: bool) -> None:
    data = load(path, create, strict=args.strict)
    if data is None:
        return
    servers = data.setdefault("mcpServers", {})
    if not isinstance(servers, dict):
        print(f"skip {path}: mcpServers is not an object", file=sys.stderr)
        return
    if args.preserve_entry and isinstance(servers.get(name), dict):
        patch_entry(servers[name], args, env)
        write(path, data)
        return
    entry: dict = {"command": args.command, "args": args.arg}
    if path.name == ".claude.json":
        entry["type"] = "stdio"
        entry["env"] = env
        projects = data.get("projects")
        if isinstance(projects, dict):
            for project in projects.values():
                if isinstance(project, dict) and isinstance(project.get("mcpServers"), dict):
                    project["mcpServers"].pop(name, None)
    elif env:
        entry["env"] = env
    servers[name] = entry
    write(path, data)


def merge_opencode(path: Path, name: str, args: argparse.Namespace, env: dict[str, str]) -> None:
    data = load(path, True, strict=True)
    if data is None:
        return
    data.setdefault("$schema", "https://opencode.ai/config.json")
    mcp = data.setdefault("mcp", {})
    if not isinstance(mcp, dict):
        print(f"skip {path}: mcp is not an object", file=sys.stderr)
        return
    entry: dict = {"type": "local", "command": [args.command, *args.arg], "enabled": True}
    if env:
        entry["environment"] = env
    mcp[name] = entry
    write(path, data)


def patch_entry(entry: dict, args: argparse.Namespace, env: dict[str, str]) -> bool:
    if not isinstance(entry, dict):
        return False
    if args.require_substr:
        command = entry.get("command")
        extra = entry.get("args") or []
        hay = " ".join(str(x) for x in (command if isinstance(command, list) else [command, *extra]))
        if args.require_substr not in hay:
            return False
    changed = False
    if not args.env_only:
        command = entry.get("command")
        if isinstance(command, list):
            wanted = [args.command, *args.arg]
            if command != wanted:
                entry["command"] = wanted
                changed = True
        elif command != args.command:
            entry["command"] = args.command
            changed = True
        if entry.get("args") != args.arg:
            entry["args"] = args.arg
            changed = True
    env_key = "environment" if isinstance(entry.get("command"), list) else "env"
    target = entry.setdefault(env_key, {})
    if not isinstance(target, dict):
        target = {}
        entry[env_key] = target
    for key, value in env.items():
        if target.get(key) != value:
            target[key] = value
            changed = True
    return changed


def walk(obj, name: str, args: argparse.Namespace, env: dict[str, str]) -> bool:
    changed = False
    if isinstance(obj, dict):
        entry = obj.get(name)
        if isinstance(entry, dict) and patch_entry(entry, args, env):
            changed = True
        for value in obj.values():
            if walk(value, name, args, env):
                changed = True
    elif isinstance(obj, list):
        for value in obj:
            if walk(value, name, args, env):
                changed = True
    return changed


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--name", required=True)
    parser.add_argument("--command", required=True)
    parser.add_argument("--arg", action="append", default=[])
    parser.add_argument("--env", action="append", default=[], metavar="K=V")
    parser.add_argument("--path", action="append", default=[], metavar="FILE")
    parser.add_argument("--opencode", metavar="DIR")
    parser.add_argument("--create", action="store_true")
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--preserve-entry", action="store_true")
    parser.add_argument("--no-claude", action="store_true")
    parser.add_argument("--update-existing", action="store_true")
    parser.add_argument("--env-only", action="store_true")
    parser.add_argument("--require-substr", metavar="TEXT")
    args = parser.parse_args()

    env: dict[str, str] = {}
    for item in args.env:
        key, sep, value = item.partition("=")
        if not sep or not key:
            parser.error(f"--env wants K=V (got {item!r})")
        env[key] = value

    home = Path.home()
    explicit = [Path(p) for p in args.path]
    paths = explicit or standard_paths(home, not args.no_claude)
    create = args.create or not explicit
    opencode = Path(args.opencode) / "opencode.json" if args.opencode else None

    for path in paths:
        if args.update_existing:
            data = load(path, create=False)
            if data is None:
                continue
            if walk(data, args.name, args, env):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(data, indent=2) + "\n")
                print(f"patched {path}")
        elif path.is_file() or create:
            merge_standard(path, args.name, args, env, create)

    if opencode is not None:
        if args.update_existing:
            data = load(opencode, create=False)
            if data is not None and walk(data, args.name, args, env):
                opencode.parent.mkdir(parents=True, exist_ok=True)
                opencode.write_text(json.dumps(data, indent=2) + "\n")
                print(f"patched {opencode}")
        else:
            merge_opencode(opencode, args.name, args, env)

    return 0


if __name__ == "__main__":
    sys.exit(main())
