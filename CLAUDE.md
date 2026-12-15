# CLAUDE.md

@AGENTS.md

`AGENTS.md` (imported above) holds every project rule, command and convention, shared with other agents such as Codex. Do not repeat its content here; add Claude-only notes below.

## Maintainer workflow (superpowers skills)

Follow these steps in order, for every task:

1. Make changes with `ponytail:ponytail`: the smallest complete change.
2. Plan with `superpowers:writing-plans`.
3. Build with `superpowers:executing-plans`.
4. Debug any issue or reported bug with `superpowers:systematic-debugging`.
5. Once code changes are done, review them with `superpowers:requesting-code-review`.
6. Before reporting the task done, run `superpowers:verification-before-completion`.

Designs and plans go in `docs/superpowers/specs/` and `docs/superpowers/plans/`.
