"""Applies the redesign and the lyrics view. Runs after every other 5.0 patch.

New files are in redesign/new. Changes to existing files are in
redesign/changes.patch, which fails loudly if the source underneath has moved.
"""
import pathlib, shutil, subprocess

app = pathlib.Path("Player-Yattee")
new = pathlib.Path("redesign/new")
for file in sorted(new.rglob("*.swift")):
    target = app / "Yattee" / file.relative_to(new)
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(file, target)
subprocess.run(
    ["patch", "-p1", "--forward", "--fuzz=0", "--no-backup-if-mismatch", "-i", str(pathlib.Path("redesign/changes.patch").resolve())],
    cwd=app, check=True,
)
print("Redesign and lyrics applied.")
