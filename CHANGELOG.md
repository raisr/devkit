# Changelog

What changed in the shared rules, packs and tooling, for the people who vendor
them. Read this when `/devkit-sync` asks you a question and you want to know
what is behind it.

The format follows the categories of
[Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) — `Added`,
`Changed`, `Deprecated`, `Removed`, `Fixed`, `Security`.

Sections are dated, not versioned: devkit has no releases and no tags. `main` is
the truth, and a consumer's `devkit.lock.json` records the commit and the date
it vendored. That makes a date the coordinate that both sides actually share.
This is a deliberate deviation from `forge.changelog`, recorded in
[`AGENTS.md`](AGENTS.md).

The log starts on the day devkit adopted its own workflow. Everything before
that is in the git history.

## 2026-12-30

### Changed

- **The release rules moved to `AGENTS.release.md`.** They were about 30 % of
  `AGENTS.core.md` and were loaded into every session, though they matter only
  for release work. No rule and no slug changed, so deviations and the
  *Releasing* section stay as they are. On the next `/devkit-sync`, take
  `AGENTS.release.md` together with `AGENTS.core.md`, and do not add an import
  for it: `core.git` says when to read it.
- **`/review-feature` reports what it is unsure about.** A suspicion without a
  concrete failure used to be dropped, and a model that follows that literally
  stays silent about real defects. It is now listed last as `[unsure]`, with
  what would confirm it, and is never a blocker.
- **The comment in the `CLAUDE.md` template no longer calls the file the only
  entry point.** Claude Code reads `AGENTS.md` by itself where there is no
  `CLAUDE.md`. The template keeps its import, and a repository that already has
  the file has nothing to do.
- **The `Architecture.Tests` template of `dotnet-core` uses `xunit.v3`.** NuGet
  marks `xunit` 2.x as legacy, and it only gets security fixes. The file is a
  template, so `/devkit-sync` does not change yours. To follow, replace the
  `xunit` reference in `Architecture.Tests.csproj` with `xunit.v3.mtp-off` 4.0.4
  and add `<OutputType>Exe</OutputType>`; the test code stays as it is. Plain
  `xunit.v3` does not work here: `dotnet test` refuses to run it on the .NET 10
  SDK and later without a setting in `global.json`.

### Fixed

- **Personal overrides in `.devkit/local.sh` reach every skill.** The command
  blocks in `/implement-feature` and `/create-issue` read `.devkit/config.sh`
  only, so an overridden assignee or a forge token set there had no effect.
  They now read `.devkit/local.sh` after it, where it exists.
- **`/implement-feature` names every step it stops at.** It called the commit
  message the only stop, while it also waits for the ticket draft and for the
  approach to a change that touches more than one file. It also stages the
  files it changed itself, so the commit step no longer asks which ones belong.
- **The command that adds `Architecture.Tests` to the solution passes its own
  tests.** `AGENTS.dotnet-core.md` and `AGENTS.dotnet-legacy.md` left out
  `-s Tests`, so `dotnet` created the solution folder `/src/Tests/` and two
  layout tests failed on the first run.

## 2026-12-12

### Changed

- **`gates.sh` runs every gate named on the command line.** The runner used
  to read only its first argument, so `bash .devkit/gates.sh links index
  headings` ran `links` and silently ignored the rest — a check that looked
  like three gates and was one. It now runs each named gate in the order
  given, ends with the same summary line as a full run, and refuses an
  unknown name before any gate runs. A single named gate now prints the
  summary line too. `gates.sh` is a template, so `/devkit-sync` does not
  bring this into a repository that already has one: copy `main()` from your
  stack pack's `templates/gates.sh` over your own.

### Added

- **An answered decision that is hard to reverse becomes an ADR.**
  `core.decisions` gains `core.adr`: a decision that crosses a boundary — a
  public API, the data model, a new infrastructure component, a security
  mechanism, hosting, the licence — is recorded as
  `docs/architecture/adr/NNNN-<slug>.md` with *Context*, *Decision* and
  *Consequences*, indexed in `docs/architecture/adr/README.md`. An accepted
  ADR changes only by being superseded, so why a rule exists survives the
  next edit of the document that states it. Nothing is required
  retroactively; name your own examples of ADR-worthy decisions in
  `AGENTS.md`.
- **`Architecture.Tests` checks the solution folders.** `dotnet.layout` now
  says what "mirror the directories under `src/`" means: a project sits in
  the folder named after the directories between `src/` and its project
  directory, `src/` itself has no folder, a UI directly under `src/` sits at
  the solution root, and no other folder exists — a `/Solution Items/` folder
  included. Two new tests assert it against the root `.slnx` or `.sln`. The
  tests are templates, so `/devkit-sync` does not bring them in: copy
  `SolutionFile.cs`, and the changes to `SolutionTree.cs` and
  `LayoutTests.cs`, from your stack pack's `templates/Architecture.Tests/`;
  on `dotnet-legacy` add `<Compile Include="SolutionFile.cs" />` to the
  project file as well.

### Fixed

- **The vulnerability scan no longer reads `.git` or calls home.**
  `scan-vulnerabilities.sh` hides `.git` from the Trivy container: seeing a
  Git repository, `trivy fs` read the status of every file in the working
  tree for a cache key it then threw away, which took over a minute across
  the Docker Desktop mount on Windows with `node_modules` and `bin`/`obj`
  present. It also switches off Trivy's version check and telemetry, so no
  gate run reports to the vendor. The findings do not change.
  `scan-vulnerabilities.sh` is a template, so `/devkit-sync` does not bring
  this in: copy the `trivy()` function from `templates/scan-vulnerabilities.sh`
  over your own.

## 2026-12-10

### Changed

- **A major-version upgrade is decided by the kind of dependency.**
  `core.dependencies` no longer says only "without asking": tooling, CI
  actions and everything else take a major once its request is green;
  platform-bound packages move their major only with the platform, in a
  change of its own; stateful services such as a database image only as a
  planned migration with a ticket. `dotnet.dependencies` names the
  platform-bound families (`Microsoft.AspNetCore.*`,
  `Microsoft.EntityFrameworkCore*`, `Microsoft.Extensions.*` and providers
  bound to EF Core), which follow every .NET major, STS included.
  `forge.dependencies` on both forges has the bot ignore those majors, and the
  `dependabot.yml` and `renovate.json` templates show how. Both templates are
  project-owned, so an existing repository adds the `ignore` entries or the
  package rule itself.

## 2026-12-08

### Added

- **Dependency updates are proposed on both forges.** A new rule,
  `forge.dependencies`, in both forge packs: a bot proposes updates for every
  ecosystem, CI actions and images included, weekly; version updates wait 7
  days after a release so a compromised version is usually gone before it is
  proposed, while security updates are not delayed; families released together
  are grouped; every update is a `chore`; and the gates also run on a schedule.
  The github pack installs `.github/dependabot.yml` as a template, the gitlab
  pack `renovate.json` and `.gitlab/renovate.gitlab-ci.yml` — Renovate run from
  the project's own pipeline, its image pinned by digest, with no hosted app
  holding write access. Add your ecosystems and groups there. The new
  `forge_dependencies_check` in `.devkit/forge.sh` lists what is still missing
  — alerts and security updates, the configuration, the scheduled run.

- **Node packs for npm-based tooling.** `shared/node` holds what every
  repository on Node and npm has in common: npm with a committed
  `package-lock.json` and `npm ci` for installing; exact versions only, with
  `save-exact=true` in `.npmrc`; no install scripts, with
  `ignore-scripts=true`; `engines.node` naming the major version; ES modules
  and `async`/`await`; the standard library and `node:test` first; and no
  vendor exception on npm, so every package is approved by name. The two
  `.npmrc` settings and `node_modules/` arrive as blocks. The first stack on
  it, `node-tooling`, is for scripts and command-line tools: `package.json`
  in the root, tools under `tools/` with their tests beside them, every tool
  run through a `package.json` script, and the gates `pins`, `lockfile`,
  `test` and `vulnerabilities`. Pick it with `--stack node-tooling`, beside
  another stack or on its own.

- **Known vulnerabilities are a gate.** The core pack installs
  `.devkit/scan-vulnerabilities.sh` as a template. It runs Trivy as a
  container, pinned by digest, over the repository's lock files and every
  image the project lists in `IMAGES`, and fails on High or Critical. It
  needs Docker and nothing else, so the same check runs locally, on GitHub and
  on every GitLab tier. Each run writes a JUnit report, which both forges show
  on a request, and a CycloneDX SBOM per listed image to `.devkit/reports/`,
  which the core `.gitignore` block now ignores. An exception goes in
  `.trivyignore` inside a block that opens with a comment giving the reason,
  and ends in `exp:YYYY-MM-DD`; an entry without either, or past its date,
  fails the scan. The `gates.sh` templates of `dotnet-core` and
  `dotnet-legacy` call it as the gate `vulnerabilities`; markdown's does not.
  `dotnet-core`'s `Directory.Build.props` template sets
  `RestorePackagesWithLockFile`, so NuGet writes the lock files Trivy reads.
  The gates file and `Directory.Build.props` are templates: an existing
  repository adds the gate and the property by hand, and commits the
  `packages.lock.json` files the next restore writes.

### Changed

- **External dependencies are untrusted until the maintainer approves them by
  name.** `core.boundaries` asked only for a justification, which let an agent
  add a package on its own judgement. The new `core.dependencies` requires an
  approval naming the package, its owner and why the standard library does not
  cover it; exempts only the platform vendor's packages, identified by an
  owner the registry verifies; and requires exact pinning, a lock file, no
  install scripts and a vulnerability check by a gate and on a schedule. The
  dependency lines of `core.boundaries` moved there, the major-version rule
  unchanged. `dotnet.dependencies` now points at it and names the NuGet
  prefixes reserved for `Microsoft`. `/devkit-sync` shows `core.dependencies`
  as new and `core.boundaries` and `dotnet.dependencies` as changed.

- **A .NET web application or service runs on an Aspire app host.**
  `dotnet-core.aspire` used to say only where an app host lives if a
  repository has one. It now binds every repository that names *Web or
  service* under *Releasing*: exactly one app host, which declares every
  service, database and broker the system runs with; deployment Compose files
  generated from it, never written by hand; and local development through it,
  with no hand-written Compose file next to it. A library, a desktop
  application and a repository that releases nothing are untouched. A
  repository that does without an app host records a deviation against
  `dotnet-core.aspire`. `/devkit-sync` shows the section as changed.

## 2026-12-07

### Added

- **Open decisions have a place of their own.** `core.decisions` splits work
  into three places: the roadmap for what is planned, an issue for what is
  being built, and a decision record for what still has to be decided. A
  question with nothing to build until it is answered no longer becomes a
  "chore: choose …" issue. `DEVKIT_DECISIONS` in `.devkit/config.sh` names the
  record: `discussions` — a GitHub Discussions category `Decisions` in the
  *Question / Answer* format, created once by hand — or `files:<dir>`, one
  file per open decision, which works on GitLab too. `bootstrap.sh` takes
  `--decisions` and defaults to the forge's first kind. `create-issue` files
  an open decision through the new `forge_decision_create` instead of a
  ticket. `.devkit/config.sh` is a template, so an existing repository gets no
  value: `/devkit-sync` reports the key as missing and asks for one.

- **`core.roadmap` says how a finished phase is marked in `ROADMAP.md`.** The
  phase keeps its section and its criteria, and gets one line under its
  heading: `Done: released as vX.Y.Z.` when a release finished it, added in
  the release request that cuts the changelog, or `Done.` when none did,
  added in a request of its own once the milestone is closed. Nothing else —
  no date, no links. `core.releasing` names that line among what a release
  request changes. Projects had drifted apart on this; the rule arrives with
  the next sync. `ROADMAP.md` is a template, so the comment pointing at the
  rule appears only in repositories bootstrapped from now on.

- **A UI under `src/` may be a project that is not .NET.** `dotnet.layout` now
  covers a web app built with Node, such as React with Vite: it is recognised
  by its `package.json`, lies directly under `src/` and is named `<Name>.<Ui>`
  like every other UI, and an optional `.esproj` carries the directory's name.
  The `Architecture.Tests` templates of `dotnet-core` and `dotnet-legacy` read
  `.esproj` files alongside `.csproj`, and a new test fails on a `package.json`
  anywhere but inside such a UI's directory — in a stack, in a reserved
  directory, or in a directory without the solution's name. `node_modules` is
  never searched. The templates are not re-installed by a sync: a repository
  that already has `Architecture.Tests` copies the changed files by hand.

## 2026-12-02

### Added

- **`forge_pr_list_open` lists the open pull or merge requests.** One line per
  request, whoever opened it: number, branch, check state and title. The check
  state is `success`, `failure`, `pending` or `none` on GitHub and GitLab
  alike, so a skill or session that needs to see what is open no longer has to
  call `gh` or `glab` directly. On GitLab it looks up each request's pipeline
  on its own, so it makes one call per open request.

## 2026-11-15

### Added

- **`/review-feature`, a second reading of a change before you review it.** It
  checks the branch against its ticket, its request, the rule documents and a
  list of things no gate finds — a fallback that invents data, a missing-data
  path that fails open next to one that fails closed, a text that claims more
  than the code does. It runs in a subagent that has not seen the conversation
  the change was written in, reports numbered findings with a concrete failure
  for each, and posts nothing. It only runs when you call it. `/devkit-sync`
  offers `.claude/skills/review-feature/` as new managed files; take them.
  Under either .NET stack it also offers `checks/dotnet.md`, from the shared
  .NET pack.
- **`forge_pr_body` in `.devkit/forge.sh`**, which the review reads the request
  with. `/devkit-sync` reports the adapter as changed upstream; take it.

## 2026-11-14

### Changed

- **Breaking: `dotnet.docs` requires a short XML doc comment on every type and
  member of a production project, private ones included.** Only API actions
  had to be documented, so gaps crept in unnoticed. Now every project outside
  `src/Tests/` documents its types, methods, properties, events, constructors
  and constants — private fields, local functions and generated code excepted —
  with a summary of ideally one sentence, and more only where a member needs it
  to be used correctly. The build enforces it: StyleCop.Analyzers (MIT) runs
  with SA1600 alone, every other StyleCop rule off, and CS1591 off so a public
  member is not reported twice. `dotnet-core.web` no longer suppresses CS1591.
  `/devkit-sync` brings the rules, the `.editorconfig` block and the new
  managed `src/stylecop.json`, but `src/Directory.Build.props` is a template:
  copy the new documentation section from the pack's template by hand. Under
  `dotnet-legacy`, also add StyleCop.Analyzers to the `packages.config` of every
  production project. Expect the first build to fail on every undocumented
  member.

### Fixed

- **`create-issue` and `implement-feature` respect a recorded deviation from
  `forge.changelog`.** Both used to assume the changelog entry goes under
  `## [Unreleased]`, so in a repository that keys its changelog differently
  every drafted ticket carried an acceptance criterion that could never
  truthfully be ticked. The entry now goes where the deviation in the project
  `AGENTS.md` puts it, and a ticket's criterion names that place.
  `/devkit-sync` brings the updated skills in.

## 2026-11-13

### Added

- **`core.docs` requires screenshots of a user interface.** A screen
  described only in prose is hard to recognise, and a screenshot nobody is
  required to update goes stale with the first change. In a repository with
  a user interface, every screen a document describes is now shown in a
  screenshot embedded in it, updated in the same request that changes the
  screen, stored as a PNG next to the document and named
  `<document>-<subject>.png`. How screenshots are taken — build, theme,
  size — is the repository's decision: write it into its `AGENTS.md` by hand,
  since that file is a template. `AGENTS.core.md` is managed, so
  `/devkit-sync` brings the rule in.

- **`core.working-style` says how a command for the maintainer's own machine
  is given.** An agent used to hand over the bash form only, relative to the
  repository root — a pipe into `grep` fails in PowerShell, and a relative
  `--project` path fails in any shell that is somewhere else. Such a command
  now comes in one labelled block per shell, PowerShell and bash by default,
  or once with a note when it runs unchanged in both, and it starts with a
  `cd` to the repository or uses paths that do not depend on where the shell
  is. `AGENTS.core.md` is managed, so `/devkit-sync` brings the rule in.
  Commands the agent runs itself, and the repository's scripts, are not
  affected.

## 2026-11-10

### Added

- **`dotnet.di` forbids I/O in a factory registered with the container.**
  `dotnet.async` already ruled out `.Result` and `.Wait()` in a repository's
  own code, but not a factory that connects synchronously when the container
  first hands the service out — such as a client library's `Add…Client`
  extension. Under load that factory runs under the singleton's lock while
  every waiting request holds a thread-pool thread, and on a machine with few
  cores the connect starves and times out; a large development machine never
  shows it. A service that connects when it is created is now created while
  the host starts, by a hosted service. `AGENTS.dotnet.md` is managed, so
  `/devkit-sync` brings the rule in; a registration that connects on first use
  has to move to a hosted service by hand.
- **Rules for releasing: `core.releasing`, `core.release-models` and
  `core.release-artifacts`.** The rules used to end at the merge, and every
  repository that shipped something invented its own release. `core.releasing`
  holds what is true for every release: only from a hand-made version tag, the
  version from the tag alone, the changelog cut in a release request before
  the first candidate, the gates again on the tagged commit, candidates as
  drafts, the release tagged on the accepted candidate's commit, each version
  built once and promoted through the environments, the build's shape set in
  the project, and a discarded candidate cleaned up completely.
  `core.release-models` offers trunk with tags or a stabilisation branch, and
  rules out branches per environment. `core.release-artifacts` adds the rules
  for desktop, web or service, library, static site and none. A repository
  states its model and its artifact types in a new *Releasing* section of its
  `AGENTS.md`. That file is a template, so `/devkit-sync` does not add the
  section to an existing copy: add it by hand. A repository that tagged its
  candidates before cutting the changelog changes that order.

- **`core.diagrams` says how diagrams are kept.** Every repository that drew a
  diagram had to settle the tool, the file format, the place and the embedding
  again. The rule fixes them once: draw.io, exported as an uncompressed
  `.drawio.svg` with the diagram embedded, kept next to the document that
  embeds it and named after it, embedded as a Markdown image and not listed in
  the docs index. The file stays text in `.gitattributes`, so it diffs.
- **`dotnet.tests` allows one test library, `src/Tests/<Name>.Testing`.**
  Test projects need the same helpers — stand-ins for other components,
  containers with their pinned images, the repository root — and without a
  shared place they were copied from one test project into the next. The
  library is a class library without tests, referenced by test projects only,
  and there is at most one. The `Architecture.Tests` templates of
  `dotnet-core` and `dotnet-legacy` accept its name and fail when a second one
  exists or a project outside `src/Tests/` references it. They are templates,
  so `/devkit-sync` does not update an existing copy: take `ProjectFile.cs`,
  `LayoutTests.cs` and `ReferenceTests.cs` from the pack by hand.
- **The notices gate covers several projects.** A repository that ships one
  image per service could name only one of them, although every one carries
  third-party licences. `NOTICES_PROJECT` in the `dotnet-core` `gates.sh`
  template is now the array `NOTICES_PROJECTS`, and the generator takes
  `--project` once per entry and writes one `THIRD-PARTY-NOTICES.md`: every
  package and version once, the projects named in its header. A package
  offered under a choice of licences (`Apache-2.0 OR MPL-2.0`) is recorded in
  a new `license` section of `third-party-notices.overrides.json` instead of
  failing on a licence text named after the expression. `.devkit/licenses/`
  gains `BSD-3-Clause.txt` and `PostgreSQL.txt`. All of these are templates,
  so `/devkit-sync` adds the two licence texts but does not update an existing
  `gates.sh` or generator: copy `generate-third-party-notices.cs` from the
  pack, and turn `NOTICES_PROJECT="<path>"` into `NOTICES_PROJECTS=("<path>")`
  together with the `gate_notices` function by hand. An overrides file
  without a `license` section keeps working.

### Changed

- **A failing gate prints its whole log.** The runner in every `gates.sh`
  template showed only the last 15 lines of a failing gate, so whatever came
  before them — a failing test's actual value, a build error above its
  summary, a stack trace — was lost, and in CI the run had to be repeated to
  read it. A passing gate still prints `PASS`, a skipped one `SKIP`.
  `gates.sh` is a template, so `/devkit-sync` does not update an existing
  copy: replace `tail -n 15 "${log}" | sed 's/^/    /'` in its `run_one` with
  `sed 's/^/    /' "${log}"` by hand.

## 2026-11-05

### Added

- **`create-issue` can file a ticket under a milestone.** Until now a ticket
  that belonged to a milestone had to be edited on the forge by hand after
  filing. The skill now lists the open milestones, asks for one while drafting
  the ticket, and passes it to `forge_issue_create`, which takes an optional
  fifth argument in both adapters. None remains the default. GitLab supports
  this on the free tier, so there is no degraded path as there is for blocking
  links.

## 2026-10-30

### Added

- **`dotnet-core.web` requires dedicated request and response types.** Nothing
  stopped an action from putting a domain model or a persistence type on the
  wire, so a change inside a service could break its callers. Every action now
  takes a `<Action>Request` record for a body it takes and returns a
  `<Thing>Response` record for a body it returns; no domain or persistence type
  appears in its signature. An exception carries a comment where it is
  declared.

### Fixed

- **A test project is no longer taken for a layer.** The architecture tests in
  `dotnet-core` and `dotnet-legacy` recognised a layer by its name alone, so
  `Acme.Core.Infrastructure.Tests.Unit` counted as Infrastructure: it failed
  `Put_Every_Layer_In_A_Stack`, and its reference to the project under test
  failed the Infrastructure reference rule. Every repository that tested its
  Infrastructure, as `core.tests` requires, had a red test gate. A project in
  `src/Tests/` is now neither a layer nor a host. The test files are templates:
  existing repositories copy `ProjectFile.cs` by hand.

## 2026-10-29

### Added

- **`core.logging` says when to log.** `dotnet-core.logging` only said how, so
  code shipped without a log line and production failures were hard to
  diagnose. A level table now names what must be logged as Error, Warning,
  Information and Debug, and three prohibitions apply: no log-and-rethrow, no
  `catch` that swallows, no secrets, personal data or request and response
  bodies in a log. In `dotnet-core`, the `.editorconfig` raises CA2254 to
  `warning`, so an interpolated log template now fails the build.

- **`dotnet-core.web` requires OpenAPI metadata and Problem Details.** API
  endpoints shipped OpenAPI documents without descriptions or declared
  responses, and error bodies had no common shape. Every action now carries
  XML doc comments, which reach the OpenAPI document through
  `GenerateDocumentationFile` with CS1591 left off, and declares its status
  codes with `[ProducesResponseType]`. Every 4xx and 5xx response is Problem
  Details (RFC 9457), served as `application/problem+json`.

- **`dotnet.layout` covers solutions with several stacks.** A set of services
  or a modular monolith had no place in the layout and recorded it whole as a
  deviation. The unit of the cut is now the stack — a directory of layers,
  `src/Core/` in a single-stack solution, `src/[<Group>/]<Stack>/` otherwise —
  and a stack reaches another only through its Contracts, from Infrastructure
  or a host. A stack may hold hosts such as `.Api` or `.Worker` next to its
  layers, which `src/Core/` did not allow before. New reserved directories:
  `src/Shared/` for `Shared.Contracts` and freely named Shared libraries,
  `src/Sdk/` for one SDK, and in `dotnet-core` `src/Aspire/` for the app host
  (`dotnet-core.aspire`). `Architecture.Tests` asserts all of it; the test
  files are templates, so a repository that already has them adopts the change
  by hand.

- **`dotnet.layout` has an optional Contracts layer.** What an application
  shares with its callers — request and response types, messages, a result
  type — had no place, and each type would have become a Domain exception.
  `<Name>.Core.Contracts` in `src/Core/` holds them and references nothing
  beyond the BCL, so a caller takes nothing else with it. Domain, Application
  and Infrastructure may reference it; it never references the Domain.
  `Architecture.Tests` asserts this, and in `dotnet-core` now also fails on a
  framework reference in Contracts or the Domain. The test files are
  templates, so a repository that already has them adopts the change by hand.

## 2026-10-27

### Added

- **`dotnet-core.web` makes HTTP APIs controllers.** ASP.NET Core offers
  controllers and minimal APIs, and the rules did not choose, so repositories
  drifted between the two. API endpoints are now `[ApiController]` classes
  with attribute routing. A repository that keeps minimal APIs records a
  deviation of `dotnet-core.web`. Endpoints the framework maps itself, such as
  `MapHealthChecks` and `MapOpenApi`, are unaffected.
- **`core.design` forbids magic strings and numbers.** The ban used to cover
  configuration only. A literal that carries meaning is now a named constant
  everywhere, and where the platform defines one, that one is used —
  `dotnet-core.style` names `HttpMethods`, `StatusCodes` and `MediaTypeNames`
  as examples. A literal in a test that states the expected wire format is
  exempt: it is the expectation, not a magic value.

## 2026-10-26

### Added

- **`/create-issue` sets the tickets a new one is blocked by.** It asks for the
  direct prerequisites while drafting, shows them with the draft, and records
  them after filing as the forge's own dependency links, through the new
  `forge_issue_block`. Picking "the next unblocked ticket" no longer needs the
  links set by hand. On GitLab the free tier has no blocking links; there the
  two tickets are linked as related instead, and the skill says so.

- **A template can be moved.** A template belongs to the project, but where it
  lived was always the manifest's say: a repository that moved
  `docs/architecture.md` into `docs/architecture/` saw `/devkit-sync` report it
  as `missing` on every run, and a bootstrap re-run wrote a fresh copy at the
  old path. Move the file and set the `path` of its entry in `devkit.lock.json`
  to the new place; sync and bootstrap both take the target from there. Managed
  files and blocks stay where the manifest puts them.

- **`Architecture.Tests` asserts test project names.** `dotnet.tests` has
  always required a test project to be named after one production project plus
  `.Tests.Unit` or `.Tests.Integration`, with `Architecture.Tests` as the one
  exception, but nothing checked it — a misnamed or orphaned test project
  passed every gate. A new test in `LayoutTests` names every project under
  `src/Tests/` that breaks the rule. It is a template: an existing repository
  copies `LayoutTests.cs` and `ProjectFile.cs` across by hand when
  `/devkit-sync` shows that they moved on.

### Changed

- **Breaking: grouping directories are part of a .NET project's name.**
  `dotnet.namespaces` says the namespace follows the directory structure, yet
  `dotnet.layout` put `<Name>.Domain` into `src/Core/` — so the stack pack
  broke its own rule for anyone reading it from `src/` on. A project is now
  named `<Name>`, then every grouping directory, then its own name:
  `src/Core/<Name>.Core.Domain/`, `src/Tools/<Name>.Tools.<Tool>/`. A UI
  directly under `src/` stays `<Name>.<Ui>`, and `src/Tests/` is not a segment —
  a test project is still named after the project under test. A repository on
  the old names either renames its projects, namespaces and test projects, or
  records a deviation against `dotnet.layout`. The `Architecture.Tests`
  template gains two tests that assert the names against the paths and the
  solution file; it is a template, so an existing repository copies
  `LayoutTests.cs`, `ProjectFile.cs` and `SolutionTree.cs` across by hand when
  `/devkit-sync` shows that they moved on.

## 2026-10-19

### Changed

- **`core.antipatterns` no longer bans events.** "Domain events" stood in the
  list of DDD building blocks never to be suggested, which also ruled out an
  ordinary event that records something that happened — inside a service or
  published between services through a broker. Such a repository had to record
  a deviation for a design that has nothing to do with DDD. The list now names
  value objects, aggregate roots and repositories-per-aggregate only, and says
  that events are allowed. A repository that recorded a deviation against
  `core.antipatterns` for events can drop it.

## 2026-10-18

### Added

- **`dotnet.layout` in the shared .NET rules.** `core.architecture` stated the
  dependency direction but no project cut and no directory layout, so every
  repository invented its own. The rule now fixes both for `dotnet-core` and
  `dotnet-legacy` alike: Domain, Application and Infrastructure under
  `src/Core/`, every UI directly under `src/` as a composition root without
  business logic, tools under `src/Tools/`, tests under `src/Tests/`, and the
  solution file in the repository root. A Domain reference beyond the BCL is
  allowed only when it runs in-process and is named in the project
  `AGENTS.md`, and `<Name>.Architecture.Tests` is mandatory to assert all of
  it. The rule describes the target state: a repository that does not meet it
  yet records the gap in its *Deviations* table.
- **`docs/architecture.md` as a core template.** The *Architecture* section of
  the `AGENTS.md` template already sent the project layout there, but nothing
  created the file, so every repository started it from nothing. Bootstrap now
  writes it once with three sections — *Projects*, *Directory layout* and *Why
  it is cut this way* — and `docs/README.md` lists it from the start. A
  repository that predates it sees it as `missing` in `/devkit-sync`.
- **Architecture tests as a `dotnet-core` template.** `dotnet.layout` made them
  mandatory with nothing to start from. Bootstrap now installs
  `src/Tests/Architecture.Tests/`, which reads the `.csproj` files and fails
  when Domain references anything not listed in `DomainExceptions.cs`, when
  Application or Infrastructure reach outwards, when one UI references
  another, when a project lies outside `src/Core/`, `src/Tools/`,
  `src/Tests/` and the top of `src/`, or when the solution is not in the
  repository root. Add it to the solution once by hand; bootstrap does not
  edit the solution.
- **The same architecture tests for `dotnet-legacy`.** The same checks under
  the same test names, as an old-style project with `packages.config` on
  MSTest 2.2.10 and C# 7.3, reading `packages.config` as well as the project
  files. MSTest, not xUnit: it is what the Visual Studio template for .NET
  Framework uses, and xUnit 2.x there drags `NETStandard.Library` and its
  dependency tree into `packages.config`.

### Changed

- **`dotnet.layout` names the test project `Architecture.Tests`**, without
  the `<Name>.` prefix, because a template cannot land at a path that depends
  on the solution's name. The Domain exceptions are listed in
  `DomainExceptions.cs` inside it, and the project `AGENTS.md` points there
  instead of restating them. A repository that already follows the rule
  renames its project, or records the old name as a deviation.

### Fixed

- **The `dotnet-legacy` `restore` gate restores `packages.config`.** It ran
  `msbuild -t:restore`, which only covers `PackageReference`, leaves a
  `packages.config` project untouched and still exits 0, so a fresh clone
  passed `restore` and then failed `build` on missing packages. It now passes
  `-p:RestorePackagesConfig=true`. `.devkit/gates.sh` is a template: an
  existing repository adds the flag by hand.
- **The `dotnet-legacy` `test` gate fails when a test assembly has no tests.**
  VSTest exits 0 when it discovers nothing — a missing adapter, an assembly
  that fails to load — so the gate was green while nothing ran. Each assembly
  now gets a run of its own with `RunConfiguration.TreatNoTestsAsError=true`.
  An existing repository copies the new `gate_test` by hand.

## 2026-10-17

### Added

- `forge_issue_edit` in both forge adapters. A ticket that was wrong when it
  was filed could only be corrected by calling `gh` or `glab` directly, which
  the rules call a bug — `forge_pr_edit` had the request side, nothing had the
  issue side. It is for the correction before work starts; a finding made while
  working a ticket still goes into `forge_issue_reply`, and `forge.issues` is
  unchanged.
- **A merged request ticks its ticket.** The Definition of Done was ticked box
  by box in the request, but the ticket kept every box empty, so a closed
  ticket read as an unfulfilled contract. After the merge, `forge.review` now
  syncs the checkbox state from the request into the ticket and lists every box
  left open in one comment with its reason. `forge.issues` names this as the
  one edit to the description after work starts; the wording of a criterion
  still never changes.
- **`DEVKIT_ASSIGN_ISSUES` in `.devkit/config.sh`.** A request was always
  assigned to `DEVKIT_ASSIGNEE`, a ticket never, and a repository that wanted
  its tickets assigned had to do it by hand after every filing. With `yes`,
  `create-issue` assigns each new ticket to `DEVKIT_ASSIGNEE` through a new
  optional argument on `forge_issue_create`. It starts on `no`, and a
  repository bootstrapped before the key existed reads as `no` too — add the
  line by hand to turn it on, since `config.sh` is a template sync never
  rewrites.
- **A request carries its issue's milestone.** `forge_pr_create` set none, so
  milestone and release views on the forge listed the issues but not the
  requests that closed them. `forge.requests` now requires the milestone of
  the closed issue, `forge_issue_milestone` reads it in both adapters, and
  `forge_pr_create` takes it as an optional last argument — an issue without a
  milestone still yields a request without one.
- **EF migrations count as generated code** in the shared .NET `.editorconfig`
  block, for both `dotnet-core` and `dotnet-legacy`. EF writes them with a BOM
  and a block-scoped namespace and rewrites them on every model change, so the
  `dotnet-core` format gate went red on a branch whose own code was clean.
  `**/Migrations/*.cs` is now `generated_code = true`. EF6's
  `Migrations/Configuration.cs` is the exception: people maintain its `Seed`
  method, so it stays under the style rules. On `dotnet-legacy` the build was
  never affected — code-style rules do not run in an old-style project's build
  — so there the change only quiets the editor. A repository that carries such
  a section locally can drop it after the sync.
- **A third-party notices gate for `dotnet-core`** (`dotnet-core.notices`).
  A repository that ships a distributable build owes the licences of the
  packages inside it: MIT and Apache-2.0 make the copyright notice and the
  licence text travelling with the software a condition. The pack now installs
  a generator, `.devkit/generate-third-party-notices.cs`, that writes
  `THIRD-PARTY-NOTICES.md` from what `dotnet publish` actually ships — its
  `deps.json`, per runtime identifier, including the .NET runtime of a
  self-contained build — with licence metadata from a pinned `nuget-license`.
  A fourth gate, `notices`, regenerates into a temporary file and fails when
  the committed one is stale. It is off until `NOTICES_PROJECT` in
  `.devkit/gates.sh` names the shipped project, so a library is not held to
  it. Needs the .NET 10 SDK. An existing repository is offered the generator,
  its overrides file and the licence texts by `/devkit-sync`; its own
  `gates.sh` is a template, so the gate itself is copied in by hand.

### Changed

- **Breaking: the target framework lives in the project file, in both .NET
  stack packs.** `dotnet-legacy.targets` and the central-properties rule in
  `dotnet-core.compiler` said the target framework was set once in
  `Directory.Build.props`. It never took effect: MSBuild imports that file
  before the project file's own properties, and every project Visual Studio or
  `dotnet new` creates sets the target framework itself, so the project file
  won — measured with `msbuild -getProperty`. The rules now say a property
  lives where it takes effect. The target framework (and on `dotnet-core`
  `Nullable` and `ImplicitUsings`) stays in each project file, all projects on
  the same value; `Directory.Build.props` keeps only what no project file sets.
  The `Directory.Build.props` templates drop the values that were dead, and the
  legacy one drops `<Version>`, which an old-style project takes from
  `AssemblyInfo.cs`. The slugs are unchanged. A repository that already moved
  these values out of its project files into `Directory.Build.props` has a
  working build but now departs from the rule: record it as a deviation, or
  move them back.
- **The GitLab adapter and the `dotnet-legacy` pack are no longer untried.**
  Both were written from a command surface and shipped with a warning saying
  so. Each has now run against a sample repository on GitLab — an ASP.NET Core
  application, and an ASP.NET MVC application on .NET Framework 4.8 from the
  Visual Studio templates — and the defects listed under *Fixed* came out of
  that run. The warnings in `forge.sh`, `AGENTS.dotnet-legacy.md` and the
  legacy `gates.sh` now say what was verified instead. The GitLab adapter
  reads glab's JSON output throughout and was verified with glab 1.117.0; an
  older glab may lack `--output json --jq`.

### Fixed

- **On GitLab, ticking a ticket after a merge no longer deletes its first
  heading.** `forge_issue_body` cut the body out of `glab issue view` at the
  first blank line, but glab ends its header with `--`, so the output started
  inside the body and lost `## Description`. Written back through
  `forge_issue_edit`, that loss became permanent. Both `forge_issue_body` and
  `forge_issue_milestone` now read glab's JSON output (`--output json --jq`),
  which returns the stored description unchanged.
- **On GitLab, `create-issue` sees the type labels that exist.**
  `forge_labels_list` printed the ID column of `glab label list` instead of
  the names, so every label was reported missing and the skill offered to
  create labels the repository already had. It now reads glab's JSON output.
- **On GitLab, `forge_issue_list_open` prints the contract format.** It passed
  glab's table through — and on an empty project a sentence — where the
  contract and the GitHub adapter print `<number>|<labels>|<title>`, one line
  per open issue and nothing when there is none.
- **On GitLab, `forge_pr_line_comments` prints only line comments.** It ran
  the same command as `forge_pr_comments` and printed the whole request —
  header, description and every comment — so a review round could not tell
  which comment belonged to which line. It now prints `<path>:<line>  <body>`
  for each comment on a diff line, read from glab's JSON output.
- **On GitLab, `forge_check`, `forge_issue_view`, `forge_pr_view` and
  `forge_pr_comments` print the contract format.** They passed glab's text
  view through. `forge_pr_comments` was the one that misled: it printed the
  request's description and system notes ahead of the comments, so the
  description read as one of them. All four now read glab's JSON output.
  GitLab has no review decision, so `review=` in `forge_pr_view` is its
  detailed merge status — `not_approved` while an approval is missing.
- **The `dotnet-legacy` test gate finds the test assembly Visual Studio
  names.** It looked for `*.Tests.*.dll`, which needs something between
  `.Tests.` and `.dll`, so it missed `Sample.Tests.dll` — the default for a
  test project created next to a .NET Framework application — and failed with
  "no built test assemblies found" on tests that built and passed. The pattern
  is `*.Tests.dll` now. A repository that already has the gate keeps its own
  copy, since `gates.sh` is a template: correct the pattern there by hand.
- **The `dotnet-legacy` test gate runs under Git Bash.** It passed `/nologo`
  to `vstest.console.exe`, and Git Bash turns an argument starting with `/`
  into a Windows path, so VSTest read `C:/Program Files/Git/nologo` as a test
  source and failed. The option is `--nologo` now, which VSTest accepts and
  Git Bash leaves alone. As with the pattern above, correct an existing copy
  of `gates.sh` by hand.
- **The `dotnet-legacy` test gate finds test assemblies named by
  `dotnet.tests` again.** The pattern change above, from `*.Tests.*.dll` to
  `*.Tests.dll`, made the gate miss `<Project>.Tests.Unit.dll` and
  `<Project>.Tests.Integration.dll` — the names the rule prescribes — so it
  found no tests in a repository that follows it. The gate now matches both
  patterns: the rule's names, and the suffix-free `*.Tests.dll` that is both
  the rule's one exception and the Visual Studio default. A copy of `gates.sh`
  that took the earlier correction needs this one too.

## 2026-09-21

### Fixed

- **`.gitattributes` is a devkit block now, not a managed file.** It was
  installed `managed`, so a bootstrap replaced the file whole and every line
  the repository had was gone — silently, and `managed` then forbade putting it
  back. A documentation repository lost the rules that kept its Office and
  diagram files out of text handling. `text=auto` guesses right for those most
  of the time, which is what made this the bad kind of bug: it did not fail, it
  waited.

  The devkit lines now sit between `# >>> devkit:core >>>` and
  `# <<< devkit:core <<<` at the top of the file, and everything below them is
  the project's. Git takes the last line that matches a path, so a project line
  under the block wins — the same resolution order `.editorconfig` and
  `.gitignore` already rely on.

  **What a repository bootstrapped before this has to do:** nothing, if it never
  edited `.gitattributes`. The next bootstrap recognises the devkit's own copy
  from the hash in `devkit.lock.json` and the block replaces it. If the file was
  edited, nothing is removed — the project's lines and the devkit's cannot be
  told apart from the outside — the block goes in above them, and the run prints
  a `MIGRATION` note naming the file. Keep your own lines and delete the devkit
  ones that are now below the block; left there they override it.

## 2026-09-18

### Added

- A **`markdown` stack pack**, for a repository whose product is prose rather
  than code — documentation, a handbook, a specification. Install it with
  `--stack markdown`. It brings `AGENTS.markdown.md` (one topic per file, how
  documents are indexed, relative links, ATX headings) and a `.devkit/gates.sh`
  with three gates: every relative link resolves to a file that exists, every
  document under `docs/` has a row in the index next to it, and every document
  has exactly one H1 with no level skipped under it.

  The gates need `git`, `find`, `awk` and `sed` and nothing else. A
  documentation repository is cloned by people who have no toolchain installed,
  and a gate they cannot run is a gate that does not bind them.

  Until now such a repository had to bootstrap without a stack, which works but
  leaves it with no `.devkit/gates.sh` at all — while `core.gates` requires one
  and `implement-feature` calls it. Leaving `--stack` off is still right for a
  repository built on something with no pack; it is no longer what a Markdown
  repository has to settle for.

### Fixed

- Bootstrap no longer ends with *"no .sln/.slnx found — set SLN in
  `.devkit/gates.sh` yourself"* when nothing it installed asks for a solution
  path. The note now follows the files rather than the flags: it appears only
  where an installed template really carries the placeholder, and it names that
  file. A repository on `--stack markdown`, or on no stack at all, is no longer
  sent to edit a key that was never there.

## 2026-09-16

### Added

- The fixture now proves what happens when two stacks set the **same**
  `.editorconfig` key: the stack named last on the `--stack` line wins, because
  blocks land in pack order and a later section overrides an earlier one. It was
  the case the block mechanism exists for and the one nothing had ever
  exercised, since no two shipped packs disagree about a key. If you install two
  stacks that overlap, the flag order is the decision — it is not arbitrary and
  it is now asserted in both directions.

- A `sync` gate. `collect.sh` is what every `/devkit-sync` decision is made
  from, and nothing checked that it reported the truth. It now has a test that
  builds its own upstream, provokes each situation — changed upstream, edited
  locally, changed on both sides, a block that lost its marker, a template that
  moved on, a template that is gone, an orphan — and asserts the columns. The
  judgement itself stays out of reach of a script; `test/README.md` says which
  two cases a human still walks.

- `forge_issue_reply` in both forge adapters. `forge.issues` has always sent a
  finding made while working a ticket into a comment rather than into the
  description, but the contract could only read issues and create them — so the
  one place the rule points at was unreachable through it. The same gap
  `forge_pr_reply` closed for requests, one level up.
- A **Documentation** line in the request body, required by `forge.requests` in
  both forge packs: which document was updated, or `n. a.` with the reason none
  needed it. `core.docs` already made documentation part of the change, but
  nothing ever asked for evidence that it happened, so failing it was invisible
  at review time. The changelog line has worked this way from the start; this is
  the same mechanism for the other half.
- The **Definition of Done** is now copied into the request body as checkboxes
  and ticked box by box, rather than only its deviations being mentioned. A
  fulfilled contract should read as one.
- `forge_pr_reply` and `forge_pr_edit` in both forge adapters. `forge.review`
  has always required a review round to end with a reply on the request, but
  the contract had no function that writes one, and none that corrects a
  request body — so the prescribed loop could only be walked by calling `gh` or
  `glab` directly, which the rules call a bug. Both take a body file, for the
  same reason `forge_issue_create` does.

### Changed

- `test` is now a ticket type and a label, not only a commit type. `forge.commits`
  had always allowed six conventional-commit types while `forge.issues` and
  `forge.labels` named five, so a test-only change could be committed but not
  ticketed. Both forge packs now list the same six words. A repository that
  already ran this workflow needs the `test` label created once — the
  `create-issue` skill reports it as missing until then.

## 2026-09-14

### Added

- `docs/using-devkit.md` — the guide for a project adopting the devkit:
  bootstrap with worked examples for a new and an existing repository, what to
  settle in the first ten minutes, daily work, and `/devkit-sync`.

### Fixed

- Re-running `bootstrap.sh` now keeps `DEVKIT_FORGE` and `DEVKIT_STACKS` in
  `.devkit/config.sh` in step with the flags it was given. Those two keys name
  the installed packs and are read by `/devkit-sync` to decide which files to
  compare, so a stale value did not merely misinform: a stack added by a second
  bootstrap run stayed invisible to every later sync. The rest of the file is
  still the project's and is never rewritten.
