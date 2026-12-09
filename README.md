# ESP

Electronic stability for codebases that agents write: a rule, a skill and a test base class of about 120 lines that keep a codebase from doing the same job in several ways.

A car's ESP (Electronic Stability Program) compares where the driver steers with where the car goes, and when the car starts to drift, it brakes one wheel to bring it back. A guard here compares the code with the one way a job is done, and goes red when the code drifts from it. Like ESP, it corrects and does not take the wheel, and like ESP, it has an off switch for the driver who drifts on purpose: an `allow` entry, or a deliberate bypass that review sees.

## The problem

Agents copy the code they read. When a project has two ways of doing one job (two ways to call the LLM, two ways to count days, two ways to make a UUID), an agent that needs the job copies whichever it read last. A second way breeds a third.

That state is **drift**: one job done two or more ways. It is rarely a bug on the day it appears. It becomes one when the ways part: the one call site that skips the cost ledger, the one screen that counts a day as 86,400 seconds.

## The loop

1. **Find** the drift. Review finds some; the `/drift` skill scans recent commits or one area for jobs done more than one way.
2. **Converge** every site on one way, in one series of commits.
3. **Guard** it: add a test that goes red when the old way comes back.
4. **Let the guard die** with the feature. A guard fails when the code it protects is gone, so it is deleted instead of rotting.

The full rule, written for an agent's instructions, is [`skills/drift/RULE.md`](skills/drift/RULE.md).

## A guard

```ruby
class LlmCallsTest < ConventionTest
  guard "app code opens an LLM chat through Llm.chat",
    scope: "app/**/*.rb",
    allow: [ "app/models/llm.rb" ],
    canonical: [ "app/models/llm.rb", /def self\.chat\b/ ],
    forbidden: /RubyLLM\.chat\(/,
    example: "response = RubyLLM.chat(model: MODEL)",
    use: "Llm.chat(model:), which records what the call cost"
end
```

`Llm.chat` wraps the library call and records its cost. A direct `RubyLLM.chat(` works, passes every other test, and spends money that no report shows. When an agent copies it from an old file, the guard fails with the rule, what to use and every site:

```
app code opens an LLM chat through Llm.chat. Use Llm.chat(model:), which records what the call cost instead of:
  app/models/translator.rb:3
```

A guard checks more than the old way. It fails when:

| Check | Why |
|---|---|
| a `scope` glob matches no file | the feature is gone: delete the guard |
| the `canonical` pattern is gone | the right way it points to no longer exists |
| an `allow` glob leaves out no file, or an `allow` path is outside the scope or holds no old way | the exception is stale |
| `forbidden` does not match `example` | the pattern catches nothing, and nobody would notice |
| `forbidden` matches in the scope | the old way is back |

The `example` is the old way as it was written, ideally taken from the commit that removed it. It proves the pattern works and shows a reader what the guard forbids; a regex alone rarely does.

Files come from `git ls-files`, so build output and other ignored files never reach a guard.

## Two more

A day is not 86,400 seconds. Where a day starts at a set local hour and the clocks change twice a year, only the calendar object counts days:

```ruby
guard "the scheduler counts the user's days, not 86,400-second days",
  scope: [ "app/models/card.rb", "app/models/cards/**/*.rb" ],
  canonical: [ "app/models/calendar.rb", /def days_between\b/ ],
  forbidden: %r{/\s*1\.day\b|\*\s*1\.day\.to_i|86_?400\b},
  example: "((Time.current - last_review_at) / 1.day).to_i",
  use: "calendar.days_between(from, to)"
```

`crypto.randomUUID()` exists only in a secure context, so it throws on a phone that opens the dev server over plain `http://`. A guard is a regex, so it covers JavaScript, ERB, CSS, Swift and YAML as well as Ruby:

```ruby
guard "JavaScript makes UUIDs through utils/uuid, which works outside a secure context",
  scope: [ "app/javascript/**/*.js", "app/javascript/**/*.svelte" ],
  allow: [ "app/javascript/utils/uuid.js" ],
  canonical: [ "app/javascript/utils/uuid.js", /export function uuid\b/ ],
  forbidden: /crypto\.randomUUID\b/,
  example: "const tabId = crypto.randomUUID()",
  use: "uuid() from utils/uuid"
```

## What a guard is not

**Not a proof.** A guard catches the way an agent copies from nearby code. It does not catch a deliberate bypass (`public_send`, a variable that holds the method name); that is for review. Keep the regex as narrow as the accidental copy. A guard is a coarse net under the mistakes you can predict.

**Not a linter rule.** Some old ways need the structure of the code. "A `rescue` that logs the error and moves on, instead of reporting it" is one:

```ruby
forbidden: /^[ \t]*rescue\b.*\n(?:(?![ \t]*(?:rescue|ensure|end)\b).*\n)*?[ \t]*Rails\.logger\.error\b/
```

The regex works, but it fakes a parse of the `rescue` body. A custom RuboCop cop (or ESLint rule, or SwiftLint rule) sees that body directly. When the regex starts to fake a parser, move the rule to the language's linter.

**Not a behaviour test.** Two queries that count the same thing differently look nothing alike in the source. A test that runs both and compares them holds that convergence.

**Not an architecture rule.** "Controllers do not call the vendor client" is a boundary between layers. Packwerk, ArchUnit and their kind check boundaries.

## Neighbours

- **Clone detectors** (flay, PMD CPD, jscpd, [exhale](https://github.com/tools4imps/exhale-ruby)) find code that looks the same in two places. Drift is mostly the opposite: one job written in two different ways. On the app these guards come from, a clone detector found real copies and none of the known drift.
- **Linters with custom rules** (RuboCop, ESLint's `no-restricted-syntax`, semgrep, ast-grep) can forbid a pattern with a message and are more precise than a regex. A guard adds what such a rule leaves to you: it fails when the right way it names is gone, when an exception goes stale and when its pattern misses its own example. It also covers every file type with one mechanism.

## Use it

1. Copy [`skills/drift/`](skills/drift/) into your agent's skills folder (`~/.claude/skills/drift/` for Claude Code). It is user-invoked: `/drift`, `/drift HEAD~20`, `/drift app/billing`, `/drift guards`.
2. Paste [`RULE.md`](skills/drift/RULE.md) into your `AGENTS.md` or `CLAUDE.md`, and change the places it names if yours differ.
3. Copy [`convention_test.rb`](skills/drift/convention_test.rb) to `test/test_helpers/` (Minitest, with or without Rails) and require it from your test helper. Guards go in `test/conventions/`.

The base class is meant to be copied, not installed: it becomes your code, and you change it like your code.

## Porting

For RSpec, Vitest, pytest or any other runner, an agent ports the base class. [`conformance/`](skills/drift/conformance/) proves the port behaves the same:

- [`cases.json`](skills/drift/conformance/cases.json): guards and the problems each must report, as problem kinds (`scope_gone`, `canonical_gone`, `allow_unused`, `allow_outside_scope`, `allow_clean`, `no_example`, `example_missed`) and `path:line` sites. Compare those, not message text.
- [`fixture/`](skills/drift/conformance/fixture/): the files the cases read. Copy it to an empty temp directory, run `git init` there, and write `skipped/copy.rb` containing `RubyLLM.chat(model: "copy")`: `.gitignore` hides it, and a case checks that no guard reads it.
- [`conformance_test.rb`](skills/drift/conformance/conformance_test.rb): the Minitest runner (`ruby conformance_test.rb`). A port gets the same runner in its own language.

The semantics a port keeps:

- Files: `git ls-files --cached --others --exclude-standard`, sorted.
- Globs: `**/` matches zero or more directories, `*` stays inside one, `{a,b}` is an alternation. An `allow` entry with `*`, `?`, `{` or `[` is a glob; otherwise it is one path.
- Patterns: `^` and `$` match at every line; `.` does not match a newline unless the pattern has flag `s` (Ruby `/m`, JavaScript and Python `s`). A site is the line where the match starts.

## Where it comes from

A Rails app with Svelte and an iOS client, written mostly by agents. It holds 262 guards in 159 files, whose scopes cover Ruby, ERB, CSS, Swift, Svelte, JavaScript, Markdown, TOML, YAML and JSON.

## License

MIT
