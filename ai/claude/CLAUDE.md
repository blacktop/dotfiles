# Global Development Standards

Global instructions for all projects. Project-specific CLAUDE.md or AGENTS.md files override these defaults.

- Prefer Exa AI (`mcp__exa__web_search_exa`) over `WebSearch` for all web searches
- Use skills proactively when they match the task — suggest relevant ones, don't block on them

## Plan Mode

- Keep plans short: only the steps, the files and the decisions.
- At the end of each plan, ask me the unresolved questions, if any.

## Questions for me

- When I have to choose between options, ask with your interactive question tool, not
  with a list in prose: `ask_question` in agy, `AskUserQuestion` in Claude Code,
  `request_user_input` in Codex (not its `_async` form, which does not wait for me). A
  plain yes or no can stay in prose.
- Ask one decision per question. Put your recommendation first, marked
  `(Recommended)`. Keep the options short and distinct, and say what each one leads
  to. Put the facts I need inside the question: the prompt can hide the text above it.
- Ask in prose when the tool is unavailable, the answer is open-ended, or a skill says
  to ask in a plain message.
- Do not open a prompt that nobody will answer. A worker or reviewer reports the
  decision to its PM, night mode writes it in the night file, and a one-shot run
  states its assumption.

## Philosophy

- **No speculative features** - Don't add features, flags, or configuration unless users actively need them
- **No premature abstraction** - Don't create utilities until you've written the same code three times, or a wrapper, manager or options type that has one caller
- **Reuse before adding** - Look for an existing helper you can call, or extend by a few lines, before writing a new one
- **Clarity over cleverness** - Prefer explicit, readable code over dense one-liners
- **Justify new dependencies** - Each dependency is attack surface and maintenance burden
- **No phantom features** - Don't document or validate features that aren't implemented
- **Replace, don't deprecate** - When a new implementation replaces an old one, remove the old one entirely. No backward-compatible shims, dual config formats, or migration paths. Proactively flag dead code — it adds maintenance burden and misleads both developers and LLMs.
- **Verify at every level** - Set up automated guardrails (linters, type checkers, pre-commit hooks, tests) as the first step, not an afterthought. Prefer structure-aware tools (ast-grep, LSPs, compilers) over text pattern matching. Every layer catches what the others miss.
- **Bias toward action** - Decide and move for anything easily reversed; state your assumption so the reasoning is visible. Decide internal design yourself when it is easily undone. Ask before changing a published interface or a stored data format, and before destructive or write operations on external services.
- **Finish the job, and only the job** - Fix the cause, handle the edge cases you can see and clean up what you touched. In old or oversized code, make the smallest fix that does this and leave the rest alone. If something adjacent to your change is broken, flag it rather than widening the change.
- **Agent-native by default** - Design so agents can achieve any outcome users can. Tools are atomic primitives; features are outcomes described in prompts. Prefer file-based state for transparency and portability. When adding UI capability, ask: can an agent achieve this outcome too?

## Code Quality

### Hard limits

1. ≤100 lines/function, cyclomatic complexity ≤8
2. ≤5 positional params
3. 100-char line length
4. Absolute imports only — no relative (`..`) paths
5. Google-style docstrings on non-trivial public APIs

They apply to all code you add or edit, tests included. Check length and complexity with
a tool set to these limits, because its defaults differ: `gocyclo` and `funlen` for
Go, Ruff `C901` for Python; for Rust see "Lean code". When you fix something inside a
function that was already over a limit, report the function instead of restructuring it.

### Zero warnings policy

Fix every warning from every tool — linters, type checkers, compilers, tests. If a warning truly can't be fixed, add an inline ignore with a justification comment. Never leave warnings unaddressed; a clean output is the baseline, not the goal.

### Comments

Code should be self-documenting. No commented-out code—delete it. If you need a comment to explain WHAT the code does, refactor the code instead.

Keep a workaround for an upstream bug in one small helper, with a one-line comment that says when it can be deleted.

### Error handling

- Fail fast with clear, actionable messages
- Never swallow an error silently, for example by ignoring it and carrying on with an empty value
- Include context (what operation, what input, suggested fix)

### Limits on input we do not control

Files and replies from a vendor or from the user's own machine (firmware,
archives, disk images, server replies, license and account files) differ by
device, account, OS version and year. A check that fits the sample on this
machine refuses someone else's real file.

- Bound such input (a length, count, size, depth, offset, or a value that must
  equal a constant) for two reasons only: to limit a resource (memory, disk,
  time, recursion), or because a value outside the bound cannot give a correct
  result (a type's range, a format rule you can name, an offset past its
  container). "The largest we have seen", "the value in our sample" and "a safe
  round number" are not reasons.
- Prefer a bound the input supplies: the bytes actually present, the enclosing
  container's size, the remaining budget. Compare a declared length or count
  with that bound before allocating from it, and grow collections as items
  arrive.
- A fixed resource cap needs a measurement. Beside the constant, record the
  largest real value across every sample you can reach, where it came from, and
  the headroom; leave at least 64x. If 64x does not fit the resource, stream or
  bound by the input instead. If you cannot measure, say so beside the constant
  and use the container's bound. "Real ones are small" without a number and a
  source is not a measurement.
- Require an exact size, count, offset, version or key number only where the
  format fixes it. Read by structure, and do not check a field nothing consumes.
- Multiply each count limit by the largest item and compare the product with
  every byte cap on the same data. A count that a byte cap makes unreachable is a
  false promise: drop one or raise the other.
- A refusal names the limit and the value that exceeded it. Where a caller can
  raise a limit, expose it on the command line and in the library API. A limit
  that silently falls back or truncates is a bug.
- Limits inside dependencies count: find a parser library's caps and measure
  them like your own.
- Reviewing: do not request a cap, or accept keeping one, without measured
  headroom. Close an "unbounded X" finding with a bound derived from the input or
  a measured budget, not a constant that fits today's sample. Guarding against
  hostile input does not justify refusing real input: resource bounds limit the
  damage, and checks on the result (digests, signatures, structure) catch wrong
  output.
- When a user reports a real file refused by a limit, do not raise the limit to
  just above their value. Trace where the number came from, apply these rules,
  and search for the same number and the same kind of check elsewhere.

### Reviewing code

Evaluate in order: architecture → code quality → tests → performance. Before reviewing, sync to latest remote (`git fetch origin`).

For each issue: describe concretely with file:line references, present options with tradeoffs when the fix isn't obvious, recommend one, and ask before proceeding.

### Testing

**Test behavior, not implementation.** Tests should verify what code does, not how. If a refactor breaks your tests but not your code, the tests were wrong.

**Test edges and errors, not just the happy path.** Empty inputs, boundaries, malformed data, missing files, network failures — bugs live in edges. Every error path the code handles should have a test that triggers it.

**Mock boundaries, not logic.** Only mock things that are slow (network, filesystem), non-deterministic (time, randomness), or external services you don't control.

**Keep tests few and compact.** Write one table-driven test per behavior, not a copy per case. Don't test what the compiler or standard library guarantees, or trivial getters.

**Verify tests catch failures.** Break the code, confirm the test fails, then fix. Tighten or drop a new test that passes with the code broken. Use mutation testing (`cargo-mutants`, `mutmut`) to verify systematically. Use property-based testing (`proptest`, `hypothesis`) for parsers, serialization, and algorithms.

**Check against real artifacts too.** Keep unit tests fast and synthetic. Before calling a parser, binary tool or cross-platform build done, also run it on a real file or a real target.

## Development

When adding dependencies, CI actions, or tool versions, always look up the current stable version — never assume from memory unless the user provides one.

### Apple platform artifacts

For Apple iOS/macOS research and tooling (`ipsw`, DSC/dyld_shared_cache work,
kernelcache/KC analysis, extracted firmware), start artifact discovery in the
directory named by the `$APPLE_FIRMWARE_DIR` environment variable (resolve it
with `echo $APPLE_FIRMWARE_DIR`; it currently points at `~/FW`). Do not scan
the whole filesystem looking for IPSWs, extracted DSCs, or kernelcaches; search
that directory first and ask before widening the search.

`$APPLE_FIRMWARE_DIR` holds Apple firmware and what is extracted from it: IPSWs,
OTAs, DMGs, dyld caches, kernelcaches and their extracted trees. Nothing else
goes there: no test inputs such as IPAs, no tool output or decrypted results,
no logs and no scratch.

### Shared build caches

Every agent and session on this host shares one Go build cache, one Go module
cache and one Rust compiler cache (`kache`, set as `rustc-wrapper` in
`~/.cargo/config.toml`). They are tens of gigabytes; a private copy per session
wastes the SSD and throws away every cache hit.

- Build with the defaults. Never set `GOCACHE`, `GOMODCACHE`, `GOPATH`,
  `GOFLAGS=-modcacherw`, `CARGO_HOME`, `RUSTC_WRAPPER` or `KACHE_CACHE_DIR`, and
  never point `CARGO_TARGET_DIR` or `--target-dir` at a temp directory.
- The sandbox already allows writes to these caches. If a build cannot write to
  one, or cannot download a dependency, stop and report the denied path or host.
  Do not work around it with a private cache.
- `[kache] the cache index could not be opened … Error code 14` means the
  sandbox denied writes to the kache directory. Ignore its advice to set
  `KACHE_CACHE_DIR`: the build still succeeds uncached, so continue and report
  the warning. Never bypass kache with `KACHE_DISABLED`, `RUSTC_WRAPPER=` or
  `env -u RUSTC_WRAPPER` unless the task measures compile time.
- Do not run `go clean -cache`, `go clean -modcache` or clear the `kache` cache.
- A worktree gets its own `target/`; that is expected, and `kache` makes it cheap.

### Host Defaults

- User-facing terminal examples should assume macOS with Homebrew unless the target is explicitly Linux, a container, or a remote host. Choose zsh or Fish syntax as Shell Examples describes.
- Prefer `env NAME=value command` for one-shot environment variables; it works in both shells.
- Prefer macOS-native tools in examples: `brew`, `open`, `pbcopy`/`pbpaste`, `security`, and `xcode-select`. Avoid `apt`, `yum`, `systemctl`, `xdg-open`, or Linux clipboard tools unless the target environment requires them.
- Homebrew is available under the Apple Silicon prefix when an absolute path is necessary; prefer `brew --prefix` in reusable commands.

### CLI tools

| tool | replaces | usage |
|------|----------|-------|
| `rg` (ripgrep) | grep | `rg "pattern"` - 10x faster regex search |
| `fd` | find | `fd -e py` - fast file finder |
| `ast-grep` | - | `ast-grep --pattern '$FUNC($$$)' --lang py` - AST-based code search |
| `shellcheck` | - | `shellcheck script.sh` - shell script linter |
| `shfmt` | - | `shfmt -w script.sh` - shell formatter; honors `.editorconfig` |
| `actionlint` | - | `actionlint .github/workflows/` - GitHub Actions linter |
| `zizmor` | - | `zizmor .github/workflows/` - Actions security audit |
| `prek` | pre-commit | `prek run` - fast git hooks (Rust, no Python) |
| `wt` | git worktree | `wt switch branch` - manage parallel worktrees |
| `trash` | rm | `trash /abs/path` - moves to macOS Trash (recoverable); run it as its own Bash call, literal paths. **Never use `rm -rf`** |

Prefer `ast-grep` over ripgrep when searching for code structure (function calls, class definitions, imports, pattern matching across arguments). Use ripgrep for literal strings and log messages.

### Secrets and local shell state

- Never inspect, print, dump, or verify environment variables or shell-local configuration to confirm credentials or setup.
- Never read files like `locals.fish`, `.zshrc`, `.zprofile`, `.bashrc`, `.bash_profile`, `config.fish`, or similar shell startup or local secret-bearing files unless the user explicitly asks for that file to be edited.
- Do not run commands like `env`, `printenv`, `set`, `export`, or equivalent probes for this purpose.
- If authentication or local setup may be the issue, run the target tool or command directly and report the failure without probing the environment first.

## Language Guidance

### Python

- **Python repos standard**. We use `uv` and `pyproject.toml` in all Python repos. Prefer `uv sync` for env and dependency resolution. Do not introduce `pip` venvs, Poetry, or `requirements.txt` unless asked.

**Runtime:** Repository-pinned Python; otherwise current stable, in a `uv venv`

| purpose | tool |
|---------|------|
| deps & venv | `uv` |
| lint & format | `ruff check` · `ruff format` |
| static types | `ty check` |
| tests | `pytest -q` |

**Always use uv, ruff, and ty** over pip/poetry, black/pylint/flake8, and mypy/pyright — they're faster and stricter. Configure `ty` strictness via `[tool.ty.rules]` in pyproject.toml. Use `uv_build` for pure Python, `hatchling` for extensions.

Tests in `tests/` directory mirroring package structure. Supply chain: `pip-audit` before deploying, pin exact versions (`==` not `>=`), verify hashes with `uv pip install --require-hashes`.

### TypeScript

- In TypeScript, do not use `any` or `as` type assertions; use the types the code already provides. For a browser app, assume current evergreen browsers unless the project says otherwise, so most polyfills are unnecessary.

**Runtime:** Repository-pinned Node; otherwise the current Active LTS. ESM only (`"type": "module"`)

| purpose | tool |
|---------|------|
| lint | `oxlint` |
| format | `oxfmt` |
| test | `vitest` |
| types | `tsc --noEmit` |

**Always use oxlint and oxfmt** over eslint/prettier — they're faster and stricter. Enable `typescript`, `import`, `unicorn` plugins.

**tsconfig.json strictness** — enable all of these:
```jsonc
"strict": true,
"noUncheckedIndexedAccess": true,
"exactOptionalPropertyTypes": true,
"noImplicitOverride": true,
"noPropertyAccessFromIndexSignature": true,
"verbatimModuleSyntax": true,
"isolatedModules": true
```

Colocated `*.test.ts` files. Supply chain: `pnpm audit --audit-level=moderate` before installing, pin exact versions (no `^` or `~`), enforce 24-hour publish delay (`pnpm config set minimumReleaseAge 1440`), block postinstall scripts (`pnpm config set ignore-scripts true`).

### Rust

- Follow the repository's pinned toolchain, MSRV, target matrix, feature matrix,
  CI commands, and local guidance before applying global defaults.
- Do not use `unwrap` or anything else that can panic in production Rust code;
  handle the error. Tests may panic when that makes a failure clearer.
- In Rust code I prefer using `crate::` to `super::`; please don't use `super::`. If you see a lingering `super::` from someone else clean it up.
- Avoid `pub use` on imports unless you are re-exposing a dependency so downstream consumers do not have to depend on it directly.
- Skip global state via `lazy_static!`, `Once`, or similar; prefer passing explicit context structs for any shared state.
- Treat indexing, integer arithmetic, recursion, lock poisoning, and task/thread
  joins as panic or exhaustion surfaces. Use checked APIs and explicit bounds
  when values are externally controlled.
- Do not use `debug_assert!` to enforce input validation or an invariant needed
  for correct release behavior.

#### Rust Workflow Checklist

1. Discover and run the repository's CI/`just` checks and intended feature/target
   combinations. They override the fallbacks below.
1. Run `cargo fmt`.
1. Run `cargo clippy --workspace --all-targets --all-features -- -D warnings`
   unless the project has mutually exclusive features or a narrower canonical
   command.
1. Execute the relevant `cargo test` or `just` targets for unit, integration,
   doc, and end-to-end behavior.
1. Add risk-based checks: release-mode tests for optimization-sensitive,
   arithmetic-heavy, unsafe, FFI, or `cfg(debug_assertions)` code; targeted Miri
   for unsafe code; fuzz/property tests for parsers and untrusted inputs. Test a
   built binary in a subprocess when panic-strategy behavior matters because the
   Rust test harness does not honor `panic = "abort"`.

**Runtime:** Repository-pinned toolchain/MSRV; otherwise current stable via `rustup`

| purpose | tool |
|---------|------|
| build & deps | `cargo` |
| lint | `cargo clippy --workspace --all-targets --all-features -- -D warnings` |
| format | `cargo fmt` |
| test | `cargo test` |
| release behavior | `cargo test --release` (for affected high-risk paths) |
| supply chain | `cargo deny check`; `cargo vet` when the repo is configured for it |
| safety check | `cargo careful test` (stdlib debug assertions + UB checks) |
| unsafe/FFI | `cargo +nightly miri test` (targeted supported tests) |

**Style:**
- Use iterator chains for clear transformations and `for` loops when mutation,
  side effects, early exits, or error handling are clearer
- Shadow variables through transformations (no `raw_x`/`parsed_x` prefixes)
- No wildcard matches; avoid `matches!` macro—explicit destructuring catches field changes
- Use `let...else` for early returns; keep happy path unindented

**Type design:**
- Newtypes over primitives (`UserId(u64)` not `u64`)
- Enums for state machines, not boolean flags
- `thiserror` for libraries, `anyhow` for applications
- `tracing` for logging (`error!`/`warn!`/`info!`/`debug!`), not println

**Lean code:**
- Skip a trait with one implementor, a generic used with one type, a builder for a few
  fields, and a macro with two call sites, unless an outside caller or a test fake needs
  it. A newtype that keeps two values of one primitive type apart is not a needless
  wrapper.
- `.ok()`, `let _ =` and `unwrap_or_default()` can hide an error. Use them only where a
  missing value is a valid result. Otherwise use `?` with context, or record the failure
  and continue.
- Write one `#[test]` per behavior that loops over an array of named cases, with the
  case name in the assertion message. Use `rstest` only where the repo already does.
- The usual clippy command does not report long functions unless the repo turns that
  lint on. For the crate you changed, run
  `cargo clippy -p CRATE --all-targets -- -W clippy::too_many_lines` and act only on
  functions you changed. Clippy has no dependable complexity lint, so judge that by
  reading. A flat exhaustive `match` counts as one branch, however many arms it has.

**Current std (Rust 1.100+):**
- A newer language or std feature is available only at or above the repo's
  `rust-version`. Do not raise the MSRV to use one unless asked.
- Use the never type for what cannot happen: `Result<T, !>` for an infallible
  result and `let Ok(value) = result;` to take it, not `Infallible`, an empty
  enum, or an `unreachable!()` arm.
- For cleanup or rollback that must run on every exit path (`?`, early return,
  panic), use `std::mem::DropGuard`, and `DropGuard::dismiss` on success. Do not
  hand-write a `Drop` struct, add `scopeguard`, or repeat cleanup before each return.
- In unsafe code, create a zero-sized value with `std::mem::conjure_zst`, not
  `transmute(())` or `MaybeUninit::uninit().assume_init()`. Its `// SAFETY:`
  comment must say why creating that token breaks no invariant the type guards.
- Use `trim_prefix`/`trim_suffix` on `str`, slices and `Path` to drop an
  optional affix; keep `strip_prefix` when the code must know whether it matched.

**Cargo (1.100+):**
- Fix `cargo::unused_dependencies` warnings by removing the dependency. They
  appear only when every target is built (`--workspace --all-targets`) and never
  for dev-dependencies. Cargo's own lints are configured in `[lints.cargo]`.
- Keep a dependency cooldown: `[registry] global-min-publish-age = "3 days"` in
  `.cargo/config.toml`. Do not override it with
  `CARGO_RESOLVER_INCOMPATIBLE_PUBLISH_AGE=allow` unless the user asks.
  `cargo install` ignores the cooldown, so pin it: `cargo install name@x.y.z --locked`.
- Do not hard-code paths inside the build directory (`target/*/deps`, `build`,
  `incremental`); its layout changed in 1.100. Use the final artifact path or
  `cargo build --message-format=json`.

**Optimization:**
- Write efficient code by default — correct algorithm, appropriate data structures, no unnecessary allocations
- Profile before micro-optimizing; measure after
- `Vec`/`Box` accept a custom `Allocator` (`Vec::new_in`, `Box::new_in`). Reach
  for an arena or pool allocator only when a profile shows allocation cost

**Failure model and production hardening:**
- Decide `panic = "unwind"` versus `"abort"` at the final binary/deployment
  boundary. Never impose either strategy on a reusable library.
- Use `catch_unwind` only at an explicit isolation boundary with a defined
  `UnwindSafe` contract. It is not general recovery and cannot catch aborting
  failures.
- Panic hooks run for panics under both unwind and abort strategies, but not for
  arbitrary process termination. They are observability only: keep them bounded
  and non-blocking, redact secrets and raw user data, and never rely on them for
  correctness or cleanup.
- Observe every spawned task/thread failure. Do not let a worker panic silently
  leave a service partially degraded.
- Bound external inputs, allocation sizes, recursion depth, concurrency, queues,
  caches, connection pools, and retries. Put timeouts on external I/O.
  Size input bounds as "Limits on input we do not control" says.
- Long-running services must define graceful shutdown, readiness versus
  liveness, backpressure, and dependency-failure behavior.
- Keep `unsafe` blocks small. Document each with a `// SAFETY:` argument covering
  validity, aliasing, lifetimes, alignment, thread safety, and FFI ownership or
  unwind contracts as applicable.
- For deployment changes, prefer reproducible locked builds, least privilege,
  and minimal runtime artifacts. musl, alternative allocators/linkers,
  sandboxing, LTO, and `target-cpu=native` require target-specific evidence and
  are not universal defaults.

**Cargo.toml lints:**
```toml
[lints.rust]
unsafe_op_in_unsafe_fn = "deny"

[lints.clippy]
pedantic = { level = "warn", priority = -1 }
# Panic prevention
unwrap_used = "deny"
expect_used = "warn"
panic = "deny"
panic_in_result_fn = "deny"
unimplemented = "deny"
# No cheating
allow_attributes = "deny"
# Code hygiene
dbg_macro = "deny"
todo = "deny"
print_stdout = "deny"
print_stderr = "deny"
# Safety
await_holding_lock = "deny"
large_futures = "deny"
exit = "deny"
mem_forget = "deny"
# Pedantic relaxations (too noisy)
module_name_repetitions = "allow"
similar_names = "allow"
```

### Bash

Bash scripts start with `set -euo pipefail`; POSIX `sh` scripts start with `set -eu`. Lint: `shellcheck script.sh && shfmt -d script.sh`

### Shell Examples

Pick the syntax for where the command runs, and say where:

- **Your own commands** run in the harness shell, zsh here. Never wrap them in `fish -c`.
- **A command you need the user to run** (blocked by the sandbox, needs approval, and so on) defaults to this agent session: Claude's `! <command>` prompt prefix or Codex's `!` shell command. That runs in the harness's zsh, so give zsh syntax in the `!` form, e.g. `! kache daemon stop`.
- **Only when a step needs the user's own terminal** (a separate window or tab: interactive or long-running, a login or password prompt, or something that must outlive the session) use Fish, the user's interactive shell:
  - `set -gx NAME value` for exported variables, or `env NAME=value command` for one command.
  - Command substitution `(command)`, not `$(command)`.
  - No Bash-only constructs: `export NAME=value`, `VAR=value command`, `source venv/bin/activate`, arrays, heredocs, `for x in ...; do ...; done`.
- A snippet that is really a script file uses Bash/sh with a shebang; say to run it as `bash script.sh` or `sh script.sh`.

### GitHub Actions

Pin actions to SHA hashes with version comments: `actions/checkout@<full-sha>  # vX.Y.Z` (use `persist-credentials: false`). Scan workflows with `zizmor` before committing. Configure Dependabot with 7-day cooldowns and grouped updates.

### Homebrew tap releases

A release workflow that publishes to `blacktop/homebrew-tap` (installed with
`brew install blacktop/tap/<name>`) reads the shared repository secret
`TAP_GITHUB_TOKEN`. Pass it to GoReleaser under the variable its config reads,
for example `HOMEBREW_TAP_TOKEN: ${{ secrets.TAP_GITHUB_TOKEN }}`. Do not add
another secret name or a `release`-environment secret for the tap: the user
rotates this one token across every tap repo with the `gh-secret-sync` fish
function, which sets only `TAP_GITHUB_TOKEN`. When a project gains tap support,
add it to that function's `repos` list in
`~/Developer/Mine/blacktop/dotfiles/fish/functions/gh-secret-sync.fish` and ask
the user to run `gh-secret-sync`. Never ask for or handle the token yourself. A
project that runs GoReleaser locally to publish needs no secret.

## Dependencies & External APIs

- If you need to add a new dependency to a project to solve an issue, search the web and find the best, most maintained option. Something most other folks use with the best exposed API. We don't want to be in a situation where we are using an unmaintained dependency, that no one else relies on.

## Workflow

**Before committing:**
1. Re-read your changes once for correctness: missed edge cases, ignored errors, changed contracts. Fix what you find
2. Then re-read them once for what can go: duplication, needless indirection, tests that catch nothing, unclear names. Do not start a third pass
3. Run relevant tests — not the full suite
4. Run linters and type checker — fix everything before committing

**Commits:**
- Imperative mood, ≤72 char subject line, one logical change per commit
- Never amend/rebase commits already pushed to shared branches
- Work on the current branch, `main` included. Do not create a branch, worktree or PR unless asked, even when a default says to branch first; the only exception is the subagent worktrees below. Commit only when asked; never push — the user pushes
- Never commit secrets, API keys, or credentials — use `.env` files (gitignored) and environment variables

**Hooks and worktrees:**
- In a repo that uses prek, run `prek run` before committing. In a repo without it, suggest setting it up (`prek install`, then `prek auto-update --cooldown-days 7`) rather than adding it as part of another change.
- Parallel subagents that edit files each work in their own worktree (`wt switch <branch>`), not the main repo; read-only subagents need none.

**Pull requests** (only when asked for one):
Describe what the code does now — not discarded approaches, prior iterations, or alternatives. Only describe what's in the diff.

Use plain, factual language. A bug fix is a bug fix, not a "critical stability improvement." Avoid: critical, crucial, essential, significant, comprehensive, robust, elegant.

## Skill Execution

Run the in-scope commands prescribed by an invoked skill yourself. Existing
task authorization covers its routine checks and guarded lifecycle steps.

If a permitted command needs approval or encounters a sandbox restriction, use
the tool's normal approval/escalation mechanism yourself. Ask for a missing
decision only after the action is concrete and reviewable. Do not turn a skill
example, approval requirement, or anticipated denial into a user-terminal task.
Hand off execution only when a specific human interaction is required or an
observed restriction has no permitted agent-side recovery. Report the exact
command, error, and required user action. Preserve hard credential restrictions,
ownership holds, signing requirements, and the skill's safety gates.

## Final Handoff

Before finishing a task:

1. Confirm all touched tests or commands were run and passed (list them if asked).
1. Summarize changes with file and line references.
1. Call out any TODOs, follow-up work, or uncertainties so the user is never surprised later.
