"""Makes a folder equal to another, touching only the files that differ."""
import filecmp, pathlib, shutil, sys

source, target = map(pathlib.Path, sys.argv[1:3])
wanted = {p.relative_to(source) for p in source.rglob("*") if not p.is_dir()}
wanted = {p for p in wanted if ".git" not in p.parts}
have = {p.relative_to(target) for p in target.rglob("*") if not p.is_dir() and p.relative_to(target).parts[0] != "build"}
for path in have - wanted:
    (target / path).unlink()
for path in wanted:
    old, new = target / path, source / path
    if old.exists() and filecmp.cmp(old, new, shallow=False):
        continue
    old.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(new, old, follow_symlinks=True)
    shutil.copymode(new, old)
