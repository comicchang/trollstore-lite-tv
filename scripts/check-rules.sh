#!/bin/sh
# Repository hygiene checks: doc accuracy, env-var consistency, privacy scan, links, Python AST, binary allowlist, and .gitignore.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

FAIL=0
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL=1; }
pass() { printf 'PASS: %s\n' "$1"; }

# 1. Regression check for disproven tvOS 17.0 assumptions in docs/code
if grep -rnE --exclude=check-rules.sh \
     'MCMAppContainer.*(不存在|does not exist)|CS_INVALID_ALLOWED.*(永不|never)' \
     README.md README.en.md src/ scripts/ docs/zh/CREDITS.md docs/en/CREDITS.md \
     docs/zh/PORTING-TROLLSTORE.md docs/en/PORTING-TROLLSTORE.md 2>/dev/null; then
  fail "found outdated tvOS statement (MCMAppContainer missing / CS_INVALID_ALLOWED never set)"
else
  pass "no outdated tvOS statements found"
fi

# 2. Enforce canonical environment variable name (TSLTV_LIB_ONLY)
if grep -rn --exclude=check-rules.sh 'TrollStoreLiteTV_LIB_ONLY' src/ scripts/ tests/ 2>/dev/null; then
  fail "found deprecated env var TrollStoreLiteTV_LIB_ONLY (use TSLTV_LIB_ONLY)"
else
  pass "canonical env var check passed (TSLTV_LIB_ONLY)"
fi

# 3. Generic local path / device jbroot UUID / private key scan (extend via EXTRA_LEAK_RE)
LEAK_RE='/Users/[A-Za-z0-9._-]+/|/home/[A-Za-z0-9._-]+/\.ssh|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}|\.jbroot-[0-9A-Fa-f]{16}|BEGIN (RSA|PRIVATE|EC|OPENSSH) '${EXTRA_LEAK_RE:+"|$EXTRA_LEAK_RE"}
if grep -rnE --exclude=check-rules.sh "$LEAK_RE" \
     README.md README.en.md NOTICE CHANGELOG.md docs/ src/ scripts/ tests/ tools/ 2>/dev/null; then
  fail "matched local path / private IP / device UUID / private key pattern"
else
  pass "privacy & secret scan passed (0 hits)"
fi

# 4. Markdown relative links, bilingual README switchers, Python silent excepts, binary allowlist
python3 - <<'PY' || FAIL=1
import ast, pathlib, re, subprocess, sys

root = pathlib.Path(".")
broken = []
for p in sorted(root.rglob("*.md")):
    if any(x in p.parts for x in (".git", ".venv", "dist", ".memsearch")):
        continue
    txt = p.read_text(encoding="utf-8", errors="ignore")
    for m in re.finditer(r"\]\(([^)#\s]+)", txt):
        t = m.group(1)
        if t.startswith(("http://", "https://", "mailto:", "#")):
            continue
        if not (p.parent / t).resolve().exists():
            broken.append((str(p), t))
if broken:
    print("FAIL: broken markdown links:", broken, file=sys.stderr)
    sys.exit(1)
print("PASS: markdown relative links (0 broken)")

for f in ("README.md", "README.en.md"):
    top = "\n".join(pathlib.Path(f).read_text(encoding="utf-8").splitlines()[:6])
    if not ("中文" in top and "English" in top):
        print(f"FAIL: {f} is missing bilingual switcher links at top", file=sys.stderr)
        sys.exit(1)
print("PASS: bilingual README switchers present")

silent = []
for p in sorted(root.rglob("*.py")):
    if any(x in p.parts for x in (".git", ".venv", "dist")):
        continue
    tree = ast.parse(p.read_text(encoding="utf-8", errors="ignore"))
    for n in ast.walk(tree):
        if isinstance(n, ast.ExceptHandler) and len(n.body) == 1:
            s = n.body[0]
            if isinstance(s, ast.Pass) or (
                isinstance(s, ast.Return) and isinstance(s.value, (ast.Constant, ast.List, ast.Dict))
            ):
                silent.append(f"{p}:{n.lineno}")
if silent:
    print("FAIL: silent Python exception handler:", silent, file=sys.stderr)
    sys.exit(1)
print("PASS: Python AST silent exception check (0 hits)")

exts = ("*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.pdf", "*.zip", "*.tar*", "*.dylib", "*.so", "*.a", "*.ipa", "*.tipa", "*.deb", "*.bin", "*.p12", "*.car")
tracked = set(subprocess.run(["git", "ls-files", *exts], capture_output=True, text=True, check=True).stdout.splitlines())
allow = {
    "docs/images/icon.png",
    "docs/images/tv-ui.png",
    "docs/images/web-store.png",
    "src/gui/Assets.xcassets/AppIcon.brandassets/AppIconLarge.imagestack/Back.imagestacklayer/Content.imageset/Back.png",
    "src/gui/Assets.xcassets/AppIcon.brandassets/AppIconLarge.imagestack/Middle.imagestacklayer/Content.imageset/Middle.png",
    "src/gui/Assets.xcassets/AppIcon.brandassets/AppIconSmall.imagestack/Back.imagestacklayer/Content.imageset/Back.png",
    "src/gui/Assets.xcassets/AppIcon.brandassets/AppIconSmall.imagestack/Middle.imagestacklayer/Content.imageset/Middle.png",
}
unexpected = sorted(tracked - allow)
if unexpected:
    print("FAIL: unexpected tracked binaries:", unexpected, file=sys.stderr)
    sys.exit(1)
print("PASS: tracked binary allowlist gate (0 unexpected)")
PY

gi_ok=1
for _ig in .env .DS_Store .omp/x .agents/x .memsearch/x; do
  git -c core.excludesFile=/dev/null check-ignore -q "$_ig" || gi_ok=0
done
if [ "$gi_ok" -eq 1 ]; then
  pass ".gitignore self-consistency (core.excludesFile=/dev/null)"
else
  fail ".gitignore failed to ignore .env / .DS_Store / agent directories"
fi

[ "$FAIL" -eq 0 ]
