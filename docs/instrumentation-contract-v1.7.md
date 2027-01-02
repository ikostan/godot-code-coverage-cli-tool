# Instrumentation Contract v1.7

<!-- markdownlint-disable MD001 MD036 MD013 MD033 table-column-style -->

*(Godot 4.x CLI Code Coverage Tool – Pure Source Instrumentor)*

**Status**: Fully Implementation-Locked
**Contract Version**: `1.7`
**Date**: 2027-01-01
**Changes from v1.6**: Fixed outcomes for statements outside a function (§4.2, §8): `pass` and a string literal used as a comment in a class body, a line with only a semicolon, any other statement there that is not a declaration, and an indented block with an unknown header. See §14.1.
**Changes from v1.5 (in v1.6)**: Fixed outcomes for constructs found while building the block tracker (§4.2, §8): multi-line strings of every quote style, functions without a body, blocks after a semicolon, blank and comment lines inside a continuation, several simple statements on one line, and two more malformed-source cases. String escape rule stated (§4.1). See §14.1.
**Changes from v1.4 (in v1.5)**: Bracket-continuation refusal (§4.1), fixed outcomes for constructs outside the seed corpus (§4.2), `emit_function_metadata = false` (§3.4, §7), validation order and pinned `reason` strings for `hit_recorder_expression` (§3.3), error precedence (§8), and the final-newline rule for line splitting (§9.1). See §14.1.
**Changes from v1.2 (in v1.4)**: Golden-test artifact structure only (§13): one directory per corpus entry, and an optional `config.json` artifact for per-entry configuration overrides. No change to classification, mapping, metadata meaning, or error semantics. See §14.1.
**Changes from v1.1 (in v1.2)**: Resolved remaining ambiguities in disabled-instrumentation behaviour, template validation ordering, and `{path}` substitution safety.

---

### 1. Purpose

This document defines the deterministic interface and behavioral guarantees of the pure GDScript source instrumentor.

The instrumentor is a pure function that accepts:

```text
(original_source, script_path, configuration)
```

and returns either a successful `InstrumentationResult` **or** a separate `InstrumentationError`.

It must have **no dependency** on:

- `SceneTree`
- Autoloads
- Test runners (including GUT)
- Runtime coverage state
- Any Coverage singleton

**Core principle (fail-closed)**:

The instrumentor must never claim coverage correctness when it cannot prove that the transformation is safe and semantically equivalent. When in doubt, it must fail explicitly rather than produce plausible but incorrect coverage.

> **Scope note**: The "no SceneTree / runtime dependency" constraint applies only to the instrumentor itself. The runtime verification harness (and any corpus entries that exercise loading behaviour) are allowed to use the full Godot runtime.

---

### 2. Input Contract

```gdscript
class_name InstrumentationRequest
extends RefCounted

var source: String                    # Complete original GDScript source
var script_path: String               # Stable identifier (used in metadata & LCOV)
var config: InstrumentationConfig     # Explicit transformation configuration
```

| Field         | Requirement                                      |
|---------------|--------------------------------------------------|
| `source`      | Complete, unmodified original GDScript source    |
| `script_path` | Stable path used as the canonical identity       |
| `config`      | Explicit configuration (see §3)                  |

Identical inputs must always produce identical outputs (see §9).

---

### 3. Configuration

```gdscript
class_name InstrumentationConfig
extends RefCounted

var enable_instrumentation: bool = true
var include_non_executable: bool = false
var emit_function_metadata: bool = true
var hit_recorder_expression: String
```

#### 3.1 `enable_instrumentation = false`

When `enable_instrumentation` is `false` the instrumentor **must** return a successful `InstrumentationResult` containing:

- `instrumented_source` identical to the original `source`
- Complete `line_mappings` for every original line, each with `hit_record_inserted = false`
- `executable_lines` containing every line classified as `executable` (still reported, even though no recorder was inserted)
- `skipped_lines` containing every intentionally non-instrumented line (`non_executable` + `structural`)

This choice is mandatory so that golden-test artifacts have a single concrete expected value.

#### 3.2 `include_non_executable`

Controls whether lines classified as `non_executable` appear in the `line_mappings` array.

- `true` → every original line appears in `line_mappings`
- `false` → only `executable` and `structural` lines appear in `line_mappings`

`skipped_lines` is **always** complete and contains every intentionally non-instrumented line, regardless of this flag.

#### 3.3 `hit_recorder_expression`

This is a **template string** that the instrumentor substitutes before insertion. Supported placeholders (case-sensitive):

| Placeholder | Replaced with                          |
|-------------|----------------------------------------|
| `{line}`    | Original 1-based line number (integer) |
| `{path}`    | The `script_path` value (string)       |

Example values:

```text
__coverage_hit({line})
CoverageCollector.record("{path}", {line})
```

**Validation rules**

- The template is always validated, even when `enable_instrumentation = false`.
- Configuration is validated before any source line is analysed. A configuration error therefore always has `original_line = -1` and takes precedence over any error in the source (§8).
- The checks below run in this order, and the first failure is returned. Each failure is `INVALID_CONFIGURATION` with `original_line = -1`, `script_path` set from the request, and this `reason`:

| Order | Check                                        | `reason`                                                  |
|-------|----------------------------------------------|-----------------------------------------------------------|
| 1     | Template is empty                            | `hit_recorder_expression is empty`                        |
| 2     | Template contains an unknown placeholder     | `unknown placeholder {<name>} in hit_recorder_expression` |
| 3     | Template does not contain `{line}`           | `hit_recorder_expression must contain {line}`             |

- For check 2, `<name>` is the first unknown placeholder in template order.
- A template without `{line}` would record every hit without identifying its line, so it is rejected (fail-closed, §1, §15). `{path}` stays optional.
- Substitution is simple textual replacement with **no escaping**.
- If a pathological `script_path` (containing quotes, newlines, etc.) produces syntactically invalid GDScript after substitution, that is the caller's responsibility. The instrumentor does not attempt to escape or sanitise `{path}`.

#### 3.4 `emit_function_metadata`

- `true` → `functions` lists the named functions and methods of the source (§7). A named lambda is not listed in `functions`.
- `false` → function metadata extraction is bypassed, and `functions` is an empty array.

The `functions` field is always present in a successful `InstrumentationResult`, whatever this flag's value.

---

### 4. Per-Line Classification

Every original source line receives **exactly one** of the following classifications:

| Classification   | Meaning                                                                                                 |
|------------------|---------------------------------------------------------------------------------------------------------|
| `executable`     | Represents independently executable GDScript behaviour that can legitimately receive a line-hit record. |
| `non_executable` | Does not represent independently executable behaviour.                                                  |
| `structural`     | Required for syntactic structure but is not itself an independently coverable statement.                |

> `structural` does **not** mean "uncovered". It means the line itself is not assigned a normal line-hit obligation.

The classification of the constructs used in the seed corpus is fixed by the Seed Corpus Specification (*General classification rules*). §4.1 and §4.2 fix the outcome of the constructs it does not contain.

#### 4.1 Bracket continuation

After string literals and comments are stripped, if bracket depth (`()`, `[]`, `{}`) is nonzero at the end of a logical line, the instrumentor returns `UNSUPPORTED_SYNTAX` with:

- `original_line`: the line where the outermost unclosed bracket opened
- `reason`: `bracket continuation is not supported`

This applies regardless of `enable_instrumentation`. Backslash (`\`) continuation remains supported. Bracket continuation is deferred to the Seed Corpus Specification's `bracket_continuation.gd` stretch entry.

In every string form, including raw strings (`r"…"`), a backslash pairs with the character after it, as in Godot. So `\"` does not end a string, but the last quote in `"a\\"` does.

#### 4.2 Constructs outside the seed corpus

Each construct below has a fixed outcome. An implementation must not decide one of its own.

| Construct                                                              | Outcome                                             |
|------------------------------------------------------------------------|-----------------------------------------------------|
| `for` / `while` header                                                 | `structural` (like `if`)                            |
| `match` and its pattern lines                                          | `UNSUPPORTED_SYNTAX` (`match_patterns.gd` stretch)  |
| `break`, `continue`, `pass`, `return` in a function or lambda body     | `executable`                                        |
| `pass` directly in a class body or at top level                        | `non_executable` (nothing runs it, and no hit recorder can be inserted there) |
| string literal used as a comment directly in a class body or at top level, also a raw string (`r"…"`) | `non_executable` |
| line with only a semicolon                                             | `non_executable`                                    |
| any other statement directly in a class body or at top level that is not a declaration (`print(1)`, `a = 1`, `if x:`) | `UNSUPPORTED_SYNTAX` |
| indented block with an unknown header (`a:`)                           | `UNSUPPORTED_SYNTAX`                                |
| `signal` declaration                                                   | `non_executable`                                    |
| `const` declaration                                                    | `non_executable` (compile-time)                     |
| single-line `enum`                                                     | `non_executable`                                    |
| `class_name`, `@tool`, annotation on its own line                      | `structural`                                        |
| property with `get` / `set` accessors                                  | `UNSUPPORTED_SYNTAX`                                |
| compound statement on one line, including a lambda whose body is on its header line (`func f(): return 1`, `if x: return`, `arr.map(func(x): return x * 2)`) | `UNSUPPORTED_SYNTAX` (one line hit cannot show whether the lambda body ran) |
| block header or multi-line lambda after a semicolon (`x = 1; if x:`)   | `UNSUPPORTED_SYNTAX` (the line is both a header and a separate statement) |
| several simple statements on one line (`a = 1; b = 2`)                 | `executable` if any of them is, otherwise the classification of the first |
| blank or comment line inside a backslash continuation                  | `non_executable` (not `structural`)                 |
| string over several lines, in any quote style (`"…"`, `'…'`, `"""…"""`, `'''…'''`) | `UNSUPPORTED_SYNTAX`              |
| `func` without a body (`@abstract func f()`)                           | `UNSUPPORTED_SYNTAX`                                |

The instrumentor is not a full syntax check. Source that Godot rejects for another reason, such as `break` outside a loop, may still be classified. Such a script does not compile, so no coverage is reported for it.

Malformed source returns `INVALID_SOURCE`:

- mixed tab/space indentation
- a dedent that matches no open block
- an indent that no block header opens
- a block header with no indented body
- an unterminated string literal (one that no later line closes)
- a closing bracket with no opener

---

### 5. Transformation Rule

For every `executable` line selected for instrumentation:

```text
original executable statement
        ↓
hit recorder insertion
        ↓
original executable statement
```

The inserted recorder **must**:

1. Execute whenever the corresponding original statement executes.
2. Preserve the statement's semantics completely.
3. Preserve surrounding indentation and block structure.
4. Introduce no observable changes to user code other than coverage collection.
5. Identify the **original** source line number (via the substituted `{line}` placeholder).

The transformer must **never** instrument comments, blank lines, purely structural lines, the coverage implementation itself, or explicitly excluded regions.

---

### 6. Line Mapping

Coverage coordinates are always expressed in **original source line numbers**.

```gdscript
class_name LineMapping
extends RefCounted

var original_line: int                # 1-based original line number
var instrumented_lines: Array[int]    # 1-based lines in the transformed source
var classification: String            # "executable" | "non_executable" | "structural"
var hit_record_inserted: bool
```

Primary mapping direction:

```text
original line → zero or more instrumented lines
```

#### 6.1 Line-number translation for runtime errors / stack traces

The instrumentor is **not** required to provide any mapping that would allow Godot runtime error messages or stack traces (which report line numbers from the *instrumented* source) to be translated back to original line numbers.

Preserving "error / exception behaviour" (§11) refers to semantic behaviour only. Line-number translation for diagnostics is explicitly out of scope for this contract.

---

### 7. Success Result

```gdscript
class_name InstrumentationResult
extends RefCounted

var contract_version: String = "1.7"
var script_path: String
var original_source: String
var instrumented_source: String
var line_mappings: Array[LineMapping]
var executable_lines: Array[int]      # Original line numbers classified as executable
var skipped_lines: Array[int]         # Intentionally non-instrumented lines only
var functions: Array[FunctionMetadata] # Always present; empty when emit_function_metadata = false (§3.4)
```

```gdscript
class_name FunctionMetadata
extends RefCounted

var name: String
var start_line: int
var end_line: int
var class_scope: String               # Empty for top-level
var is_static: bool
```

**`skipped_lines` semantics**
Contains **only** lines that were intentionally not instrumented.
An error result **must never** be represented as a successful result containing skipped lines.

---

### 8. Error Result

Failures return a separate error object. A failed transformation never exposes a usable `instrumented_source`.

```gdscript
class_name InstrumentationError
extends RefCounted

var status: InstrumentationStatus
var script_path: String
var original_line: int = -1           # -1 when not applicable
var reason: String
```

```gdscript
enum InstrumentationStatus {
    UNSUPPORTED_SYNTAX,
    INVALID_SOURCE,
    INVALID_CONFIGURATION
}
```

**Error precedence.** A failed transformation returns exactly one error. When the source and configuration contain several, the error returned is chosen in this order:

1. Configuration errors (§3.3). Configuration is validated before any source line is analysed, so these always have `original_line = -1`.
2. Block-tracker errors: bracket continuation (§4.1), multi-line strings, one-line compound statements, blocks after a semicolon, functions without a body (§4.2), and `INVALID_SOURCE` (§4.2).
3. Classification errors: `match`, properties with `get` / `set` accessors, statements outside a function that are not declarations, and indented blocks with an unknown header (§4.2).

A block-tracker error is returned even when a classification error is on an earlier line. Within each stage, the error with the lowest `original_line` is returned.

---

### 9. Determinism Requirements

Given identical `source`, `script_path` and `configuration`, the instrumentor must produce byte-for-byte identical `instrumented_source` and metadata.

It must not depend on execution order, SceneTree state, filesystem enumeration order, timestamps, random values, or runtime coverage state.

#### 9.1 Line endings

The instrumentor treats the source as a sequence of lines split on `\n`. A trailing `\r` (CRLF) is stripped from each line before classification and is **not** re-inserted into the instrumented source. The instrumented source is always emitted with Unix line endings (`\n` only). This rule is mandatory for determinism of golden files.

A final `\n` terminates the last line; it does not start an empty one. For example, `"extends Node\n"` is one line, not two.

---

### 10. Error vs Skip Semantics

| Concept   | Meaning                                                                                                                                         |
|-----------|-------------------------------------------------------------------------------------------------------------------------------------------------|
| **Skip**  | The construct is understood and intentionally receives no hit recorder. Represented in `skipped_lines`.                                         |
| **Error** | The instrumentor cannot prove that transformation is safe/correct. Returns `InstrumentationError`; no usable `instrumented_source` is produced. |

---

### 11. Semantic Preservation Guarantees

The instrumentor must preserve:

- Control-flow behaviour
- Return values
- Error / exception behaviour (semantic, not stack-trace line numbers — see §6.1)
- Variable scope and lifetime
- Evaluation order
- Static initialisation behaviour
- Lambda behaviour
- Signal connections and emission behaviour
- Coroutine / `await` behaviour
- Indentation-sensitive block structure

Textual similarity is not required; semantic equivalence for supported constructs is required.

---

### 12. Runtime Verification Pipelines

#### 12.1 Success pipeline (default)

```text
original source
      ↓
instrument → must return InstrumentationResult
      ↓
load instrumented script
      ↓
execute known paths
      ↓
collect hits
      ↓
compare against expected executable lines / hit counts
```

#### 12.2 Expected-failure pipeline

```text
original source
      ↓
instrument → must return InstrumentationError
      ↓
assert status, original_line and reason match expectations
      ↓
done
```

---

### 13. Golden-Test Artifacts

Every corpus entry lives in its own directory. The artifact names below are fixed, so each entry's artifacts sit side by side in that directory without colliding with any other entry's:

```text
tests/corpus/
  README.md
  <entry>/
    source.gd                  # all entries
    config.json                # only if the entry overrides corpus defaults
    expected.instrumented.gd   # success entries
    expected.metadata.json     # success entries
    expected_hits.json         # success entries
    expected.error.json        # expected-failure entries
    exercise.gd                # success entries, only if #23 chooses per-entry scripts
```

- **Directory name**: the Seed Corpus Specification's source filename without `.gd` (e.g. `basic_statements/` for `basic_statements.gd`).
- **`.uid` sidecar**: `source.gd` keeps its Godot `.uid` sidecar beside it (`source.gd.uid`).
- **Exercise mechanism**: whether success entries carry an `exercise.gd` (§13.1) or are exercised by the GUT integration suite is decided by the runtime Hit Collector design task (#23). This layout accommodates either. Until #23 decides, `exercise.gd` is **conditional**: it is neither required nor forbidden, and corpus completeness checks do not test for it.

#### 13.1 Success entries

| Artifact                   | Purpose                                                            |
|----------------------------|--------------------------------------------------------------------|
| `source.gd`                | Original source                                                    |
| `config.json`              | *(optional)* Configuration overrides; see §13.3                    |
| `expected.instrumented.gd` | Deterministic golden instrumented source                           |
| `expected.metadata.json`   | Classification, mappings, executable lines, skipped lines          |
| `expected_hits.json`       | Runtime hit expectations                                           |
| `exercise.gd`              | *(conditional, pending #23)* Script that exercises the known paths |

#### 13.2 Expected-failure entries

| Artifact              | Purpose                                                     |
|-----------------------|-------------------------------------------------------------|
| `source.gd`           | Original source                                             |
| `config.json`         | *(optional)* Configuration overrides; see §13.3             |
| `expected.error.json` | Expected `InstrumentationStatus`, `original_line`, `reason` |

#### 13.3 `config.json`

**Baseline.** The baseline for every `config.json` is the Seed Corpus Specification's default configuration, not the Contract §3 defaults. A `config.json` contains only the keys the entry overrides. An absent `config.json` means the corpus defaults apply unchanged.

The corpus defaults differ from the Contract §3 defaults in two fields:

| Field                     | Contract §3 default                                      | Seed Corpus Spec default     |
|---------------------------|----------------------------------------------------------|------------------------------|
| `enable_instrumentation`  | `true`                                                   | `true`                       |
| `include_non_executable`  | `false`                                                  | **`true`**                   |
| `emit_function_metadata`  | `true`                                                   | `true`                       |
| `hit_recorder_expression` | *(none, which is `INVALID_CONFIGURATION` if left empty)* | **`__coverage_hit({line})`** |

**Allowed keys.** Exactly the `InstrumentationConfig` fields of the current published contract (§3). An unknown key is an error, so a typo cannot silently fall back to a default.

**Format.** A flat JSON object with LF line endings. Example, for `disabled_instrumentation/`:

```json
{
  "enable_instrumentation": false
}
```

---

### 14. Versioning

- Document version: **1.7**
- Every successful `InstrumentationResult` exposes `contract_version = "1.7"`.
- Any change to classification, mapping, metadata meaning, unsupported-syntax behaviour, or instrumentation guarantees requires a new contract version.
- Any change to golden-test artifact structure (§13) also requires a new contract version.

#### 14.1 Version notes

**v1.7** — statements outside a function, found while building the line classifier (#10):

- §4.2: `pass` is `executable` only in a function or lambda body. Directly in a class body or at top level it is `non_executable`, because nothing runs it and Godot does not allow a function call there.
- §4.2: a string literal used as a comment there, and a line with only a semicolon, are `non_executable`.
- §4.2: any other statement there that is not a declaration, and an indented block with an unknown header, return `UNSUPPORTED_SYNTAX`.
- §4.2: the instrumentor is not a full syntax check.
- §8: the new refusals belong to the classification stage.

The seed corpus sources, line numbers and classifications are unchanged.

**v1.6** — constructs found while building the block tracker (#11):

- §4.1: a backslash pairs with the character after it, in raw strings too, so `\"` does not end a string.
- §4.2: the multi-line string refusal covers every quote style, not only triple quotes.
- §4.2: fixed outcomes for functions without a body, blocks after a semicolon, several simple statements on one line, and blank or comment lines inside a backslash continuation.
- §4.2: an indent that no header opens, and a header with no indented body, return `INVALID_SOURCE`.
- §8: the new refusals belong to the block-tracker stage.
- §3.4: a named lambda is not listed in `functions`.

The seed corpus sources, line numbers and classifications are unchanged.

**v1.5** — unsupported-syntax behaviour, classification of constructs outside the seed corpus, and configuration validation:

- §3.3: configuration is validated before any source line; checks run in a fixed order (empty, unknown placeholder, missing `{line}`) with pinned `reason` strings. A template without `{line}` is now rejected.
- §3.4, §7: with `emit_function_metadata = false`, `functions` is an empty array; the field is always present.
- §4.1: bracket continuation returns `UNSUPPORTED_SYNTAX`; backslash continuation remains supported.
- §4.2: fixed outcomes for constructs outside the seed corpus, and the malformed-source cases that return `INVALID_SOURCE`.
- §8: error precedence (configuration, then block tracker, then classification; lowest `original_line` within a stage).
- §9.1: a final `\n` does not start an empty line.

v1.5 is a behaviour change (§14): an instrumentor that satisfies v1.4 does not necessarily satisfy v1.5. The seed corpus sources and their line numbers are unchanged.

**v1.4** — golden-test artifact structure only:

- §13: one directory per corpus entry, with fixed artifact names inside it.
- §13.1, §13.2: `config.json` added as an optional artifact.
- §13.3: `config.json` rules, with the Seed Corpus Specification's default configuration as the baseline.

v1.4 makes **no change** to classification, mapping, metadata meaning, or error semantics. An instrumentor that satisfies v1.2 satisfies v1.4 once it reports `contract_version = "1.4"`.

---

### 15. Fail-Closed Principle

**The instrumentor must never claim coverage correctness when it cannot prove safe transformation.**

This principle is non-negotiable.

---

**End of Instrumentation Contract v1.7**

<!-- markdownlint-enable MD001 MD036 MD013 MD033 table-column-style -->
