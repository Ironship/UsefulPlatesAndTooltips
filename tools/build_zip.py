"""Build one installable ZIP and check every member against the source.

    python tools/build_zip.py           # existing WoW Forever package
    python tools/build_zip.py --retail  # Retail package, Mainline TOC

Each package has one UsefulPlatesAndTooltips folder and its own TOC.
"""
import argparse
import re
import sys
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--retail", action="store_true", help="build the Retail package, including cast/channel and incoming-heal predictions")
args = parser.parse_args()
toc_name = "UsefulPlatesAndTooltips_Mainline.toc" if args.retail else "UsefulPlatesAndTooltips.toc"
toc = (root / toc_name).read_text(encoding="utf-8")
version = re.search(r"^## Version:\s*(\S+)", toc, re.M).group(1)
files = [toc_name] + [l.strip().replace("\\", "/") for l in toc.splitlines()
                                  if l.strip() and not l.strip().startswith("#")]
# The TOC is the single source of truth: a module loaded by the Retail TOC ships its textures
# and license files too, with no second list to keep in sync here.
retail_modules = sorted({name.split("/")[1] for name in files if name.startswith("Modules/")})
asset_roots = ([root / "Modules" / module for module in retail_modules] if args.retail else [root / "Modules"]) + [root / "Core"]
files += sorted(p.relative_to(root).as_posix() for directory in asset_roots for p in directory.rglob("*.tga"))
files += sorted(p.relative_to(root).as_posix() for directory in asset_roots for p in directory.rglob("LICENSE*.txt"))
files += ["LICENSE", "Bindings.xml"]
if args.retail:
    files.append("RETAIL.md")

dist = root / "dist"
dist.mkdir(exist_ok=True)
out = dist / f"UsefulPlatesAndTooltips-{version}.zip"
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for name in files:
        z.write(root / name, f"UsefulPlatesAndTooltips/{name}")

with zipfile.ZipFile(out) as z:
    bad = z.testzip()
    if bad:
        sys.exit(f"corrupt member: {bad}")
    names = sorted(z.namelist())
    if names != sorted(f"UsefulPlatesAndTooltips/{n}" for n in files):
        sys.exit(f"unexpected members: {names}")
    for name in files:
        if z.read(f"UsefulPlatesAndTooltips/{name}") != (root / name).read_bytes():
            sys.exit(f"content differs: {name}")
print(f"{out.name}: {out.stat().st_size} bytes, {len(files)} files, verified")
