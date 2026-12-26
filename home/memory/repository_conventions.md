---
name: Repository conventions
description: Repository rename, description, website, topics and visibility rules
type: user
---

# Repository rename

When the user says to rename a project or repository, or move it to another organization, change everything in the files and on the remote. Never move or rename the local directory: that breaks a running session, so only the user does it.

- **Change:** every reference the project's naming rules say a rename changes, the remote repository's name or owner, the `origin` URL, and the description, website and topics
- **Record:** add a `TODO.AI.md` item with the old and new organization and name, the current directory, the directory the path pattern expects, and the `mv` command for the user
- **While the directory is still old:** the new names are current. Take them from `IDEA.md` and the `origin` URL, never from the directory name, and never change a new name back to match the directory
- **After the user moves it:** when the directory matches the recorded path, remove the item

# Repository metadata

Keep the remote repository's description, website and topics true; the user never does this by hand. This is standing permission to edit these three fields without asking.

| Field | Value |
|-------|-------|
| Description | One plain line saying what the project is and does, from `IDEA.md` (else the README). A placeholder (`repo for …`, the bare name) or an empty value is always replaced |
| Website | The official site, else the published documentation site (ReadTheDocs, then Pages), else empty; never guessed or derived from the name |
| Topics | A few lowercase tags: language, project type, main features |

- **When:** after the first push, whenever the source of a value changes, and whenever a placeholder or stale value is noticed
- **How:** the provider's CLI or API (GitHub: `gh repo edit --description --homepage --add-topic`; `glab`, `tea` or their APIs elsewhere)
- **Visibility:** never change it unless the user specifically says so ("make the repo public", or similar). Override: a zone repo found public is switched to private immediately (`local_system_zone.md`)
- **Never:** change the name (except on a requested rename), default branch or any other setting; edit a repository the user does not own; put private or secret information in a value
- A provider that cannot be reached or refuses is reported and does not block the work
