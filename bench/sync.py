"""Makes one folder like another. Files that are the same already keep their time.
usage: sync.py FROM TO [names in TO that stay]"""
import filecmp, os, pathlib, shutil, sys
source, target, stay = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), set(sys.argv[3:])
wanted, changed = set(), 0
for folder, folders, files in os.walk(source):
    place = pathlib.Path(folder).relative_to(source)
    (target / place).mkdir(parents=True, exist_ok=True)
    wanted.add(str(place))
    for name in files:
        path = place / name; wanted.add(str(path))
        old, new = target / path, source / path
        if new.is_symlink():
            if not old.is_symlink() or os.readlink(old) != os.readlink(new):
                if old.is_symlink() or old.exists(): old.unlink()
                os.symlink(os.readlink(new), old)
        elif not old.is_file() or not filecmp.cmp(new, old, shallow=False):
            shutil.copyfile(new, old); shutil.copymode(new, old); changed += 1
for folder, folders, files in os.walk(target, topdown=True):
    place = pathlib.Path(folder).relative_to(target)
    for name in list(folders):
        path = str(place / name)
        if path in stay: folders.remove(name)
        elif path not in wanted: shutil.rmtree(target / path); folders.remove(name); changed += 1
    for name in files:
        path = str(place / name)
        if path not in stay and path not in wanted and not name.endswith(".log"): (target / path).unlink(); changed += 1
print(f"{changed} files changed")
