# AGENTS.node.md

Rules that hold for any repository that runs code on **Node.js** and takes its
packages from npm, whatever it builds with them. They add to
[`AGENTS.core.md`](AGENTS.core.md) and never contradict it — where this file is
silent, the core rule applies unchanged.

This file is **shared**: it is not a stack pack of its own and cannot be picked
with `--stack`. A Node stack pack installs it and adds the rules that only hold
for what that stack builds.

Managed by [raisr/devkit](https://github.com/raisr/devkit) — change the rules
there, not here. Deviations go in the *Deviations* table of the project
`AGENTS.md`.

## Package manager {#node.npm}

- **npm is the package manager.** No yarn, no pnpm, no second lock file.
- `package-lock.json` is committed. It is what makes two installs on two
  machines the same install.
- **Installing is `npm ci`**, on a developer machine as in CI. It installs
  exactly what the lock file says, and fails when `package.json` and the lock
  file disagree.
- `npm install` is for changing a dependency, and only then. A change to
  `package.json` and the lock file that `npm install` produced go into the
  same commit.

## Versions {#node.versions}

`core.dependencies` asks for exact versions; on npm that means:

- **Every version in `package.json` is exact** — `1.3.0`, never `^1.3.0`,
  `~1.3.0`, `*`, `latest`, a tag, a URL or a Git reference. This holds for
  `dependencies`, `devDependencies` and `optionalDependencies`.
- `peerDependencies` are the exception: they state what a package is
  compatible with, which is a range by nature.
- `save-exact=true` in `.npmrc` makes `npm install` write exact versions. The
  pack installs it as a block.

## Install scripts {#node.install-scripts}

A package can run code on install (`preinstall`, `install`, `postinstall`).
That is the step a compromised version uses, and it runs before any review.

- **Install scripts do not run.** `ignore-scripts=true` in `.npmrc` switches
  them off for every `npm ci` and `npm install`. The pack installs it as a
  block.
- A package that cannot work without its install script needs the
  maintainer's approval like any new dependency (`core.dependencies`). The
  exception is recorded in the *Deviations* table against this slug, naming
  the package and the script, and the script is run explicitly — never by
  switching `ignore-scripts` off.

## Node version {#node.engines}

- `engines.node` in `package.json` names the supported major version, such as
  `"24"`. It is a statement of what the code is run and tested on, not a
  range of hopes.
- A new major version of Node is a change of its own, with its own request.
  Node is the platform in the sense of `core.dependencies`.

## Modules {#node.modules}

- **ES modules.** `package.json` sets `"type": "module"`, and code uses
  `import` and `export`, never `require`.
- **Asynchronous code uses `async` and `await`.** A callback API from Node's
  standard library is used in its promise form (`node:fs/promises`) or wrapped
  with `promisify` from `node:util`.
- Node's built-in modules are imported with the `node:` prefix
  (`node:path`, not `path`), so they cannot be confused with a package of the
  same name.

## Standard library first {#node.stdlib}

- **Node's standard library comes first.** A package is added only for what it
  does not cover, and `core.dependencies` decides whether it may be.
- **Tests run on `node:test`** with `node:assert`, the test runner Node ships.
  A test framework is a dependency like any other and needs the same approval.

## Dependencies on npm {#node.dependencies}

`core.dependencies` binds. **On npm there is no vendor exception**: Node.js
publishes no packages a repository needs at run time, and everything on the
registry comes from a third party. Every package — including `@types/*` and
any package from a large vendor — is approved by name.

## Vulnerabilities {#node.vulnerabilities}

Known vulnerabilities are checked by the `vulnerabilities` gate, which runs
`.devkit/scan-vulnerabilities.sh` over `package-lock.json`. `npm audit` is no
substitute: it reads only the npm advisory database, and the gate has to be
the same on every stack.
