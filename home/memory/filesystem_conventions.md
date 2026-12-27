---
name: Filesystem conventions
description: Check a path's type before using it; creating, wrong types, links and the one deletion case
type: user
---

# Path checks

These rules are about what code and scripts do with their paths. They give the AI no licence to delete anything itself.

Check the type, not just the name.

| Expected | Shell test |
|----------|------------|
| Directory, or a link to one | `test -d` |
| Regular file, or a link to one | `test -f` |
| Program to run | `test -f` and `test -x` |
| Socket, named pipe | `test -S`, `test -p` |
| Anything | `test -e` |
| Nothing | `! -e` and `! -L`: a broken link fails `-e` but still occupies the name |

In code, follow links for a type test and do not follow them for "nothing": Go `os.Stat` (`IsDir()`, `Mode().IsRegular()`, type bits), `os.Lstat` returning `fs.ErrNotExist`; Rust `std::fs::metadata`, `std::fs::symlink_metadata` returning `NotFound`.

- **Missing:** a directory or file that may be created is created, with its parents; anything required that cannot be created is an error naming the path
- **Wrong type:** an error naming the path, what was expected and what was found. Never delete, rename or replace it to make it fit (one exception below)
- **Not expected:** where nothing should be, something there is an error or is left alone, never overwritten
- **A check that fails for another reason** (permission denied, I/O error) is an error, not "missing"
- **Links** count as what they point to, unless a rule says a link is not followed or accepted; a link is never replaced by a real file or directory
- **Where another user or process could swap the path,** check what was actually opened (the handle), not only the name
- **App directories** (config, data, cache, log, backup; `/config` and `/data` in a container): any directory below one is created by whatever needs it; being unable to create one on a writable filesystem is a bug

## A file where a directory belongs

Delete it and create the directory only when all of these are true:

- the path is, or is inside, the app's or script's own tree. Where it is decides, not how it was named: a flag, variable or setting pointing elsewhere never makes a file there deletable
- it is a regular file: not a link, socket, pipe or device
- the deletion is logged as a warning naming the path

In doubt, do not delete: report the wrong type. A directory where a file is expected is never deleted.
