# Contributor / AI guide

Read [specs/algorithm.md](specs/algorithm.md) and [PROJECT.md](PROJECT.md) before touching any port. Keep implementations independent and APIs idiomatic, with shared units, JSON keys, and behavior. Prefer standard libraries. Explicitly document capability gaps instead of pretending unsupported transports work. Test with loopback servers by default; real Cloudflare load tests are opt-in. Keep CLI stdout machine-readable in JSON mode; never log proxy credentials. Do not publish packages or merge changes automatically. Update tests and documentation alongside implementation changes.

## GitHub Actions maintenance

Use the latest stable upstream major tag for every action, verified against official releases and action metadata. Do not confuse action versions with language/compiler versions; retain the tested language matrix unless intentionally changing it. Check raw job logs as well as conclusions, including expected disconnect counts, unexpected exceptions and deprecation warnings. Dependabot checks Actions updates weekly; review and test its PRs before merging. If the newest upstream action still uses a deprecated runner runtime, document the limitation rather than inventing a newer tag or suppressing warnings.

The expansion target is now 30 independent languages; keep new ports experimental until verified. Do not use wrappers around another cfspeed implementation. Document subprocess transport overhead and continue compatibility, transport correctness and benchmark work alongside new ports. Kotlin and Swift use the documented Ubuntu runner tools; Dart and Ruby setup actions follow the stable-major update policy.

## Language inventory and placeholder policy

Use the canonical [language inventory](PROJECT.md#language-inventory) before proposing or implementing another language. Remaining reserved directories contain only README placeholders; use the existing reserved path instead of creating a duplicate. Do not count placeholders as working ports, add them to CI, or advertise binaries/packages until source and tests exist. When implementing a placeholder, update its README, root README, inventory and CI together. Mark verification status only after reviewing the actual CI logs. Binary targets are separate from the language count.

V and Odin CI downloads are pinned to upstream compiler releases and verified using published SHA-256 digests. Review compiler upgrades separately from Actions major updates.
