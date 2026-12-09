---
name: drift
description: Scan recent work or one area of the project for drift (one job done two or more ways) and audit the drift guards.
disable-model-invocation: true
---

# Drift scan

Drift and guards are defined in [`RULE.md`](RULE.md) in this directory; the project's `AGENTS.md` may carry a copy of it with its own places. Read it first. This skill finds drift the guards do not cover yet and checks that every guard still protects something. It reports; it changes code only after the user picks what to converge.

The project's `AGENTS.md` names where its guards and its architecture TODO live. When it names neither, the defaults are `test/conventions/` and `docs/architecture/TODO.md`. A project without a guard base class gets [`convention_test.rb`](convention_test.rb) from this directory (Minitest, with or without Rails). For another test runner, port it with the same fields (`scope`, `canonical`, `forbidden`, `example`, `allow`, `use`) and the same semantics, and make the port pass [`conformance/cases.json`](conformance/cases.json) the way [`conformance/conformance_test.rb`](conformance/conformance_test.rb) runs it.

A scheduled run cannot invoke the skill (it is user-invoked only): its prompt says to read this file and follow it. Such a run is **unattended**: it stops after the report.

## Scope

From the arguments:

- nothing, or a fixed point (`HEAD~20`, a date, a SHA): **recent** mode. The point defaults to 7 days ago; turn a date into a commit with `git rev-list -1 --first-parent --before="<date>" HEAD`. The files in scope are `git diff --name-only --diff-filter=d <point> HEAD` plus uncommitted changes (`git status --porcelain`). Read the history with `git log --first-parent <point>..HEAD`: a merge brings in its branch's commits, so count and cite first-parent commits. Deleted files (`git diff --name-only --diff-filter=D <point> HEAD`) are not classified; search the repo for leftovers of them (their class names, partial names, routes, CSS classes) and report each leftover.
- a path or a domain word (`app/tools`, `admin`, `Billing`): **area** mode, every file in it.
- `guards`: only step 3.

Every repo search skips build output, archived docs (`docs/archive` or what the project's `.ignore` hides) and `.scratch`: build output floods the results, and the other two hold past or working notes, not the current way.

## Steps

1. **Collect the known register.** Read the architecture TODO (open items and noted ones) and list the guards. A finding already there is reported as known, with its item or guard. When a finding only partly overlaps an item, report it as known with the item and list as new only the sites or ways the item does not name.

2. **Classify every file in scope.** For each, name the jobs it does that other code also does: a handler's error reply, reporting a rescued error, choice of an external model or provider, broadcasting, HTTP clients and CSRF, table, empty-state and form markup, component mounting and teardown, schema shapes, job retry, URL hosts and config values, naming of a domain concept. In recent mode, take the jobs from the diff hunks first (`git diff <point> HEAD -- <file>`): the changed lines are where new drift enters. For each job, search the whole repo, then read, for its other sites and sort them into ways. A file is done when each of its jobs is marked **one way**, **drift** (two or more ways, with every site as `path:line` and a count per way), or **known**.

   Above ~40 files in scope, in either mode, split the files across subagents and give each this step and the register from step 1. In area mode split by subdirectory; in recent mode, first group files one commit changed the same way (forty views that got the same edit are one unit), then split the units.

   Drift is two ways of doing the same job. A deliberate variant named in code or docs (a separate helper, an ADR, a comment saying why) is one way with variants; report it only if the reason no longer holds. Different jobs that look alike are not drift: name both jobs and move on.

3. **Audit the guards.** Run the guard tests (`bin/rails test test/conventions` in a Rails project). A guard red on "is gone" is dead: its feature or canonical way was removed. A guard red on an `allow` entry or on its own `example` names the line to remove or the pattern to fix. For each guard, also:
   - check by reading whether the code now makes the old way impossible on its own (the only API left, a removed constant); such a guard is redundant;
   - search for its `forbidden` pattern outside its `scope`, in files the scope renders or includes (components, partials, helpers); each match is a scope gap.

   List dead and redundant guards for deletion and scope gaps as findings.

4. **Report**, most costly drift first. For each finding: the job; the ways with counts and `path:line` sites; the way to converge on (the most common one unless another is clearly better; say why); what holds it afterwards; and the size: **converge now** (one session) or **file an item** (larger). What holds it is one of:
   - a **guard**: `scope`, `canonical`, `forbidden`, `example` and `allow` for the guard declaration, where `canonical` names the one way as it will exist after the convergence and `example` is one of the old way's sites as written today, the code the convergence deletes;
   - a **linter rule**: the old way needs the structure of the code to recognise (what a `rescue` body does, a call split over lines); name the linter and the rule;
   - **test, not guard**: the drift is in behaviour a source scan cannot see (two queries that count the same thing differently); name the test that would compare them;
   - **no guard**: the old way has one site and nothing invites copying it; say why.

   Then the guard audit. End with one line per finding the user can answer yes or no to.

## After the report

For each finding the user accepts: converge every site, add what holds it, run the test suite, and commit as one change; or add an item to the architecture TODO in that file's format with the evidence. Delete accepted dead and redundant guards in their own commit.
