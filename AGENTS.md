# AGENTS.md

## Ground Rules

- **Never reference the `research/` folder or any files/folders within, from anywhere outside of it.** No file outside `research/` may link to, cite, import from, or otherwise mention items in `research/`. The folder is fully self-contained; anything outside must stand on its own.
- **Never commit without explicit permission.** Do not run `git commit` (or push, tag, amend, etc.) unless the user explicitly tells you to commit at that moment. Staging, diffing, and status checks are fine; committing is not.
- Follow SOLID, DRY and YAGNI principles. Follow established design patterns, including those from the Gang of Four. Avoid anti-patterns.
- Avoid implementing deprecated code. Check the deprecation description for hints as to how to implement properly.
- Target is Ubuntu Server 26.10 on an AMD Strix Halo machine.
- Do not edit GRUB.

## Machine

This targets an AMD Ryzen AI MAX+ 395 / Radeon 8060S machine (vendor 0x1002, device 0x1586).

**DO NOT** read the properties and specs of the current development machine as it may not be the same machine.
**DO NOT** change the configuration of the current machine.

## Patches

Patches go into the `{projects}/patches/` folder.
