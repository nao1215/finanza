# Contributing to finanza

## Development setup

You need the following tools installed:

- [Gleam](https://gleam.run/) 1.14+ (`.mise.toml` pins the version CI uses for formatting)
- Erlang/OTP 27+ (CI tests 27 and 29)
- Node.js 22+ (for JavaScript-target checks)
- [just](https://github.com/casey/just) as a task runner
- [mise](https://mise.jdx.dev/) for toolchain management

Clone the repository and install the toolchain:

```console
git clone https://github.com/nao1215/finanza.git
cd finanza
mise install
just deps
```

`just` recipes source `scripts/lib/mise_bootstrap.sh`, so `mise activate`
is not required in the current shell.

## Running checks

Run the standard verification set with:

```console
just ci
```

This runs format check, lint, type check, Erlang-target build/test, and
JavaScript-target build/test. Individual commands:

| Command | Effect |
| --- | --- |
| `just format` | Reformat `src/` and `test/` |
| `just format-check` | Fail on formatting drift |
| `just lint` | Run `glinter` |
| `just typecheck` | Run `gleam check` |
| `just build-erlang` / `just build-javascript` | Per-target build |
| `just test-erlang` / `just test-javascript` | Per-target test |
| `just docs` | Build HexDocs HTML |
| `just clean` | Delete `build/` |

## Code style

- Run `gleam format src/ test/` before committing.
- The build uses `--warnings-as-errors`; fix all warnings.
- `glinter` runs in `warnings_as_errors` mode with a strict rule set
  (see `[tools.glinter]` in `gleam.toml`). The project prohibits
  `panic`, `todo`, `unwrap`, and discarded `Result`s.
- Public API (`pub fn`, `pub type`) requires doc comments.
- Keep pure, cross-target code in `src/`. The decimal coefficient must
  fit in `Number.MAX_SAFE_INTEGER` for JavaScript-target portability;
  operations that would exceed it return `PrecisionExceeded`.

## Testing financial code

- **Rounding boundaries**: include explicit cases at half-way points
  (`2.5`, `3.5`, `10.005`) for every rounding mode.
- **Round-trip**: `to_string` ∘ `from_string` must be the identity on
  normalized inputs; assert it as a property.
- **Currency mismatch**: arithmetic on different currencies must return
  a typed error, never silently coerce.
- **Reference values**: cross-check `payment`, `future_value`, and
  `present_value` against Excel / numpy-financial outputs.
- **PAN**: use only published test PANs (Wikipedia Luhn example
  `79927398713`, the standard `4111 1111 1111 1111`, etc.) — never
  real card numbers.

## Pull request expectations

- All CI checks must pass (`just ci`).
- Include tests for new behavior.
- Use [Conventional Commits](https://www.conventionalcommits.org/) for
  commit messages (`feat:`, `fix:`, `docs:`, `ci:`, ...).
- Keep each PR to one logical change.

## Bug reports

When reporting a bug, include:

- Gleam version
- Erlang/OTP version
- Node.js version if the issue is JavaScript-target specific
- Minimal reproduction code
- Expected behavior and actual behavior

## AI assistants

You may use an LLM to write a contribution. Do not add a `Co-authored-by:` trailer or a "Generated with" line for an AI tool. A pull request that has one is closed, because it shows this file was not read.

## License

Contributions to this project are considered to be released under the
project's MIT license.
