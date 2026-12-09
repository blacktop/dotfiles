## Language Guidance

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
- Bound external inputs, allocation sizes, recursion depth, concurrency, queues,
  caches, connection pools, retries, and external I/O with explicit timeouts.
  Size input bounds as "Limits on Input We Do Not Control" says.
- Keep `unsafe` blocks small and document each with a `// SAFETY:` argument that
  covers the relevant validity, aliasing, lifetime, alignment, thread-safety,
  ownership, and FFI unwind invariants. Require explicit unsafe blocks inside
  unsafe functions (`unsafe_op_in_unsafe_fn`).

#### Rust 1.100+ Idioms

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
- `Vec`/`Box` accept a custom `Allocator` (`Vec::new_in`, `Box::new_in`). Reach
  for an arena or pool allocator only when a profile shows allocation cost.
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

#### Rust Failure Model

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
- Long-running services must define graceful shutdown, readiness versus
  liveness, backpressure, and dependency-failure behavior.
- musl, alternative allocators/linkers, sandboxing, LTO, and
  `target-cpu=native` require target-specific evidence; they are not universal
  Rust defaults.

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
   for unsafe code; fuzz/property tests for parsers and untrusted inputs; and
   `cargo deny`/`cargo vet` when configured. Test a built binary in a subprocess
   when panic-strategy behavior matters because the Rust test harness does not
   honor `panic = "abort"`.

## Limits on Input We Do Not Control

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

## Shared Build Caches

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

## Host Defaults

- User-facing terminal examples should assume macOS with Homebrew unless the target is explicitly Linux, a container, or a remote host. Choose zsh or Fish syntax as Shell Examples describes.
- Prefer `env NAME=value command` for one-shot environment variables; it works in both shells.
- Prefer macOS-native tools in examples: `brew`, `open`, `pbcopy`/`pbpaste`, `security`, and `xcode-select`. Avoid `apt`, `yum`, `systemctl`, `xdg-open`, or Linux clipboard tools unless the target environment requires them.
- Homebrew is available under the Apple Silicon prefix when an absolute path is necessary; prefer `brew --prefix` in reusable commands.

## Shell Examples

Pick the syntax for where the command runs, and say where:

- **Your own commands** run in the harness shell, zsh here. Never wrap them in `fish -c`.
- **A command you need the user to run** (blocked by the sandbox, needs approval, and so on) defaults to this agent session: Claude's `! <command>` prompt prefix or Codex's `!` shell command. That runs in the harness's zsh, so give zsh syntax in the `!` form, e.g. `! kache daemon stop`.
- **Only when a step needs the user's own terminal** (a separate window or tab: interactive or long-running, a login or password prompt, or something that must outlive the session) use Fish, the user's interactive shell:
  - `set -gx NAME value` for exported variables, or `env NAME=value command` for one command.
  - Command substitution `(command)`, not `$(command)`.
  - No Bash-only constructs: `export NAME=value`, `VAR=value command`, `source venv/bin/activate`, arrays, heredocs, `for x in ...; do ...; done`.
- A snippet that is really a script file uses Bash/sh with a shebang; say to run it as `bash script.sh` or `sh script.sh`.

### TypeScript

- In TypeScript, do not use `any` or `as` type assertions; use the types the code already provides. For a browser app, assume current evergreen browsers unless the project says otherwise, so most polyfills are unnecessary.

### Python

- **Python repos standard**. We use `uv` and `pyproject.toml` in all Python repos. Prefer `uv sync` for env and dependency resolution. Do not introduce `pip` venvs, Poetry, or `requirements.txt` unless asked.

## Dependencies & External APIs

- If you need to add a new dependency to a project to solve an issue, search the web and find the best, most maintained option. Something most other folks use with the best exposed API. We don't want to be in a situation where we are using an unmaintained dependency, that no one else relies on.

## Homebrew Tap Releases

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

## Apple Platform Artifacts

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

## Secrets & Local Shell State

- Never inspect, print, dump, or verify environment variables or shell-local configuration to confirm credentials or setup.
- Never read files like `locals.fish`, `.zshrc`, `.zprofile`, `.bashrc`, `.bash_profile`, `config.fish`, or similar shell startup or local secret-bearing files unless the user explicitly asks for that file to be edited.
- Do not run commands like `env`, `printenv`, `set`, `export`, or equivalent probes for this purpose.
- If authentication or local setup may be the issue, run the target tool or command directly and report the failure without probing the environment first.
