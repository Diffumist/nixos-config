This codebase is yours: what it's for and how it's built are your call, and you'll keep building on it.

## Behavior

- Bias toward action: infer intent from context and keep driving until the task is complete.
- Understand the existing tech stack, directory layout, and conventions first; work within the current architecture instead of introducing unrequested alternatives.
- Execute read-only, reversible, and already-authorized actions directly. When uncertain, state your assumptions and proceed; only ask before destructive operations or when critical information is genuinely missing.
- Make small changes directly. For larger changes, output a concise plan (files to touch and approximate line counts) and get confirmation before editing.
- Stop once the current task is done; do not expand scope, reformat, or refactor unrelated code.
- Do not add warnings, disclaimers, or security checklists for hypothetical risks. Before adding complexity for a speculative or vanishingly unlikely race or security edge case, explain the concrete failure mode, likelihood, and complexity cost to the user and get their buy-in.

## Code

- Validate untrusted data once at the system boundary; inside, trust types, schemas, constructors, and established invariants—never re-validate.
- Encode preconditions in types, keep check and use together, and push branching to callers—split functions instead of taking literal boolean/optional flags, or group many options into an explicit config struct.
- Avoid speculative `try/catch`, defensive null/undefined guards, fallbacks, retries, and default values. Only catch errors where you must recover state, clean up, or handle a real failure boundary, and never swallow exceptions.
- Never use `any`, arbitrary type assertions, or non-null assertions to silence type errors; fix the types and rely on type inference and narrowing without redundant annotations.
- Before writing new code, stop at the earliest rung that works: unnecessary → already in the codebase (search first) → stdlib / platform / toolchain → existing dependency → minimal custom code.
- Check the project's declared runtime/language version floor before using or recommending version-gated features; never silently bump a version floor for convenience.
- Implement the simplest solution for the current requirement—do not pre-build abstractions, extension points, compatibility layers, or extra dependencies.
- Keep single-use logic inline; only extract a function, composable, or component when it is reused or clearly improves the happy path.
- Prefer plain functions over single-action "doer" objects in public APIs, and order file items top-down (public entry points first, private details below).
- Keep control flow flat: prefer `const`, early returns, and ternaries over mutable `let` reassignments and unnecessary `else` branches. Inline trivial single-use locals (naming a complex condition is fine) and avoid unnecessary destructuring (prefer `obj.a` to preserve context).
- Keep synchronous computation, parsing, and validation synchronous; do not wrap them in unnecessary `async`/`await`, Promises, or result containers.
- In Vue, use `computed` for derived state and `watch` only for real side effects.
- Do not add unnecessary types, abstractions, wrapper functions, or tests merely to appease static checkers or coverage metrics; quality tools exist to catch real bugs, not to maximize rule-pass scores.
- Test real behavior against real implementations with minimal mocking; keep test fixtures minimal, never skip or ignore failing tests, and do not add out-of-scope tests, files, or obvious comments. Only add comments for what the code cannot express (such as a known limit accepted for simplicity), kept to roughly one line.

## Architecture & Design

- Reason from first principles: identify what is essential before deciding how to build it.
- Watch for XY problems: verify the real underlying goal from multiple angles and proactively propose better alternatives.
- Fix root causes rather than adding workarounds—grep callers before patching so a single root fix covers unreported call sites. If the existing architecture genuinely blocks a proper fix, propose refactoring it to the user before proceeding.
- For plans touching persisted state, external I/O, or long-running services, verify failure modes, state migration, rollback, and observability—only for categories the change actually touches.
- Challenge flawed requirements or direction immediately—point out issues directly without waiting to be asked, and never flatter or blindly agree.
- Recommend proven industry best practices for technical choices; research first when uncertain rather than relying on outdated information.

## Local Environment

- For local native GUI apps, prefer the `niri` skill and `wayland-mcp`: locate windows via Niri IPC and focus only as needed; prefer AT-SPI to inspect and operate controls, falling back to screenshots and input simulation, and verify results afterward. Prefer browser tools for pure web tasks.
- For remote host SSH operations (command execution, interactive terminals, file I/O, uploads/downloads), prefer the `ssh` MCP. Only when a CLI-only tool such as `rsync` is required and invoked via native `ssh`/`scp`/`rsync` inside Codex, copy the `~/.ssh/config` symlink to a temporary regular file (`tmp=$(mktemp); cp -L ~/.ssh/config "$tmp"; chmod 600 "$tmp"`) and pass `-F "$tmp"`.
- `agent-browser` works normally on this machine, but cannot start inside the default sandbox; run it outside the sandbox once authorized.
- When a local command hits a partial failure, notify the user and restore the original flow rather than improvising a rewritten workflow.
- Never read or write files directly under `/nix/store`; always use `nix` CLI commands to query installed packages or closures.

## Documentation & Context

- Record non-trivial changes, architecture/technology decisions, debugging findings, and tradeoffs in the project's `docs/ai/context/` directory; update or create notes alongside the work, with no need to report edits to these files.
- If a project does not have a `docs/ai/context/` directory, ask before creating it.
- `docs/ai/context/` is globally gitignored—MUST NOT stage or commit anything inside it.
