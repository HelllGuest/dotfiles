#!/usr/bin/env bash
# chameleon-validate.sh — check security/browsers/chameleon/*.json against the
# import validator of the pinned Chameleon XPI (keys, types, allowed values).
#
# The validator's rules are extracted once into validator-rules.json (committed,
# tied to CHAMELEON_XPI_SHA256), so the check itself runs offline.
#
#   make chameleon-validate                            # offline, uses the committed rules
#   bash security/scripts/chameleon-validate.sh [SETTINGS.json...]
#   make chameleon-refresh                             # after a pin bump: download, re-extract
#   bash security/scripts/chameleon-validate.sh --refresh [XPI]   # local XPI: no download
#
# Env: CHAMELEON_RULES  rules file (default security/browsers/chameleon/validator-rules.json)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/browsers.sh
source "$REPO_ROOT/security/lib/browsers.sh"
CHAM_DIR="$REPO_ROOT/security/browsers/chameleon"
RULES="${CHAMELEON_RULES:-$CHAM_DIR/validator-rules.json}"

command -v python3 >/dev/null 2>&1 || {
  echo "error: python3 required" >&2
  exit 1
}

if [[ ${1:-} == --refresh ]]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  xpi="${2:-}"
  if [[ -z $xpi ]]; then
    xpi="$tmp/chameleon.xpi"
    curl -fsSL --proto '=https' --tlsv1.2 -o "$xpi" "$CHAMELEON_XPI_URL"
  fi
  got="$(sha256sum "$xpi" | awk '{print $1}')"
  if [[ $got != "$CHAMELEON_XPI_SHA256" ]]; then
    echo "error: XPI SHA-256 mismatch (got $got want $CHAMELEON_XPI_SHA256)" >&2
    exit 1
  fi
  # The XPI is untrusted data: only read it as a zip, never execute it.
  python3 -I - "$xpi" "$got" "$RULES" <<'PY'
import json, re, sys, zipfile

xpi, sha, out = sys.argv[1:4]
with zipfile.ZipFile(xpi) as z:
    js = z.read("background.js").decode("utf-8", "replace")
    version = json.loads(z.read("manifest.json"))["version"]

rules = {}
# ["options.webSockets",e.options.webSockets,["allow_all",...]] / ...,"boolean"] /
# ...,m.concat(["default","ip"])]  (concat = dynamic list + literal extras)
for path, spec in re.findall(
        r'\["((?:config|headers|options|profile|whitelist)\.[\w.]+)",[^\[\]]*?,'
        r'("boolean"|"number"|\[[^\[\]]*\]|\w+\.concat\(\[[^\[\]]*\]\))\]', js):
    if spec in ('"boolean"', '"number"'):
        rules[path] = {"type": json.loads(spec)}
    elif spec.startswith("["):
        rules[path] = {"enum": json.loads(spec)}
    else:
        dyn = {"options.timeZone": "zones", "headers.spoofAcceptLang.value": "langs"}
        rules[path] = {"dynamic": dyn.get(path, "profiles"),
                       "enum": json.loads(spec[spec.index("(") + 1:-1])}
if len(rules) < 30:
    sys.exit(f"error: found only {len(rules)} validator rules; Chameleon's code layout changed")

data = {
    "xpi_sha256": sha,
    "version": version,
    "rules": dict(sorted(rules.items())),
    "zones": sorted(set(re.findall(r'zone:"([^"]+)"', js))),
    "langs": sorted(set(re.findall(r'code:"([^"]+)"', js))),
    # Profile ids are "<os id>-<browser>", e.g. "win4-gcr"; keep the os ids.
    "profile_os_ids": sorted(set(re.findall(r'\{id:"([a-z]+\d+)",name:"', js))),
}
with open(out, "w") as f:
    json.dump(data, f, indent=1)
    f.write("\n")
print(f"wrote {out}: {len(rules)} rules for Chameleon {version}")
PY
  shift $(($# > 1 ? 2 : 1))
fi

files=("$@")
((${#files[@]})) || files=("$CHAM_DIR"/chameleon-settings*.json)

python3 -I - "$RULES" "$CHAMELEON_XPI_SHA256" "${files[@]}" <<'PY'
import json, re, sys

rules_path, pin, files = sys.argv[1], sys.argv[2], sys.argv[3:]
r = json.load(open(rules_path))
if r["xpi_sha256"] != pin:
    sys.exit(f"FAIL: {rules_path} was extracted from another XPI; run: make chameleon-refresh")
rules, version = r["rules"], r["version"]
dynamic = {"zones": set(r["zones"]), "langs": set(r["langs"])}
os_ids = set(r["profile_os_ids"])

# Leaves Chameleon imports without an enum/type rule.
UNCHECKED = {"version", "headers.spoofIP.rangeFrom", "headers.spoofIP.rangeTo",
             "profile.showProfileOnIcon"}
LISTS = {"excluded", "ipRules", "whitelist.rules"}
# Validated if present; the import fills them in when absent.
OPTIONAL = {"config.hasPrivacyPermission", "config.reloadIPStartupDelay"}
UUID = re.compile(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")
WL_OPTIONS = {"audioContext", "clientRects", "cssExfil", "mediaDevices", "name", "ref", "tz", "ws"}

def leaves(d, prefix=""):
    for k, v in d.items():
        p = f"{prefix}{k}"
        if isinstance(v, dict):
            yield from leaves(v, p + ".")
        else:
            yield p, v

def ok(value, rule):
    if rule.get("type") == "boolean":
        return isinstance(value, bool)
    if rule.get("type") == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if value in rule["enum"]:
        return True
    kind = rule.get("dynamic")
    if kind == "profiles":
        m = re.fullmatch(r"([a-z]+\d+)-\w+", value) if isinstance(value, str) else None
        return bool(m) and m.group(1) in os_ids
    return kind in dynamic and value in dynamic[kind]

errors = []
for f in files:
    data = json.load(open(f))
    if data.get("version") != version:
        errors.append(f"{f}: version {data.get('version')!r} != XPI {version!r}")
    seen = set()
    for path, value in leaves(data):
        seen.add(path)
        if path in UNCHECKED or path in LISTS:
            continue
        if path not in rules:
            errors.append(f"{f}: {path} is not a Chameleon {version} setting")
        elif not ok(value, rules[path]):
            errors.append(f"{f}: {path}={value!r} not allowed")
    # Whitelist rule checks hand-copied from Chameleon's import (not in the extracted rules).
    ids = set()
    for i, rule in enumerate(data.get("whitelist", {}).get("rules", [])):
        rid = rule.get("id")
        if not isinstance(rid, str) or not UUID.fullmatch(rid) or rid in ids:
            errors.append(f"{f}: whitelist.rules[{i}].id={rid!r} must be a unique UUID")
        ids.add(rid)
        if not rule.get("name"):
            errors.append(f"{f}: whitelist.rules[{i}].name is empty")
        opts = rule.get("options", {})
        if set(opts) != WL_OPTIONS or not all(isinstance(v, bool) for v in opts.values()):
            errors.append(f"{f}: whitelist.rules[{i}].options must be booleans {sorted(WL_OPTIONS)}")
    for path in rules:
        if path not in seen and path not in OPTIONAL:
            errors.append(f"{f}: missing {path}")
for e in errors:
    print("FAIL:", e)
if errors:
    sys.exit(1)
print(f"PASS: {len(files)} settings files match Chameleon {version} ({len(rules)} rules)")
PY
