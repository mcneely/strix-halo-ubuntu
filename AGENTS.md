# AGENTS.md

## Ground Rules

- **Never reference the `research/` folder or any files/folders within, from anywhere outside of it.** No file outside `research/` may link to, cite, import from, or otherwise mention items in `research/`. The folder is fully self-contained; anything outside must stand on its own.
- **Never commit without explicit permission.** Do not run `git commit` (or push, tag, amend, etc.) unless the user explicitly tells you to commit at that moment. Staging, diffing, and status checks are fine; committing is not.
- Follow SOLID, DRY and YAGNI Principles. Follow established design patterns, including those from the Gang of Four. Avoid Anti-patterns.
- Avoid implementing deprecated code. Check the deprecation description for hint as to how to implement properly.
- Target is Debian 12 or 13 on an AMD Strix Halo machine.
- NEVER reference the `research/` folder from anywhere outside of it. No file outside `research/` may link to, cite, import from, or otherwise mention `research/`. The folder is fully self-contained; anything outside must stand on its own.


Patches go into the `{projects}/patches/` folder.

This targets a AMD RYZEN AI MAX+ 395 w/ Radeon 8060S (STRXLGEN, DID 0x1586) Machine. 
**DO NOT** Read the properties and specs of the current development machine as it may not be the same machine.
**DO NOT** Change the configuration of the current machine.