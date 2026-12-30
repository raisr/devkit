# test

A sample consumer repository and the assertions a bootstrap run has to satisfy.
Nothing here is ever copied into a project; `bootstrap.sh` and `devkit-sync`
read only `project/`.

There is no test suite beyond this. What there is:

```bash
bash -n project/bootstrap.sh                 # and every other .sh

r="$(bash test/build-sample-repo.sh)"
bash project/bootstrap.sh --repo "$r" --forge github --stack dotnet-core --workflow full
bash test/check-sample-repo.sh "$r"

bash test/check-sync.sh                      # builds its own world, see below
bash test/check-markdown-gates.sh            # so does this one
bash test/check-node-gates.sh                # and this one; needs node and npm
```

## What the fixture is

`build-sample-repo.sh` makes a repository with the properties that actually
break things, rather than an empty one where the right answer and the wrong one
coincide:

- a real remote, with `origin/HEAD` pointing at the default branch
- checked out on a **feature** branch, not the default one
- already owning `Agents.md`, `Claude.md`, `.gitignore`, `.editorconfig` and
  `.gitattributes`
- a solution file in the repository root, as `dotnet.layout` prescribes, and a
  decoy copy under `.vs/` that sorts first
- a skill the devkit once shipped and dropped, next to one the project wrote

Commit identity and timestamps are fixed, so two runs produce the same hashes
and a difference between two fixtures means a real difference.

## What the checks assert

`check-sample-repo.sh` uses grep and diff, never "read the output and judge it":
the resolved default branch, the config keys, the solution path, balanced and
non-duplicated block markers, devkit blocks sitting *above* the project's own
lines with `root = true` still in the preamble, an `@`-import for every managed
rule file with no Markdown link among them, except for `AGENTS.release.md`,
which is installed but neither imported nor reported as a missing import, the
five skills, that `review-feature` names no forge command, that every skill
reading `.devkit/config.sh` reads `.devkit/local.sh` after it, that the .NET
review checks arrive with either .NET stack and not with `markdown`, that the
architecture tests reference `xunit.v3.mtp-off` and not the legacy `xunit`, that
neither the dropped file nor the project's own skill was deleted, that
`docs/architecture.md` arrives with its placeholder filled in and listed in
`docs/README.md`, and that a second bootstrap run changes nothing — an edited
`docs/architecture.md` included. Moved to `docs/architecture/` with its lock
entry updated, a third run must neither re-create it at the old path nor write
the old path back into the lock.

It asserts the migration of a managed file to a block, which `.gitattributes`
went through and any file may go through next. Two throwaway repositories are
put into the state a bootstrap before that change left behind — the devkit's
copy on disk, no markers, a lock calling it managed — one untouched and one
with a line of the project's own. The untouched copy has to end up with the
block and nothing beside it; the edited one keeps every line it had and has to
be named in the run's `MIGRATION` note. The safe half alone would pass without
the detection ever running, which is why both are there.

It also asserts the closing note about the solution path, in both directions: a
stack that needs one and has none gets the note, naming the file that carries
the placeholder, and a stack that never asked for one stays silent. The fixture
owns a solution and so can never show either, and a note that is simply never
printed would pass the silent half on its own — so two throwaway repositories
without a solution are built for it.

Then, because it leaves the fixture on two stacks: a re-run with an added stack
has to bring `DEVKIT_STACKS` in `.devkit/config.sh` with it, while leaving
`DEVKIT_WORKFLOW` — a project decision — where the project put it.

Last, the case the block mechanism exists for: **two stacks that set the same
key for the same file type**. No shipped pack can produce it — `shared/dotnet`
and `dotnet-core` both write into `[*.cs]` but share no key, and
`dotnet-legacy` has no `.editorconfig` block at all — so the script copies
`project/` to a temporary directory and adds a stack pack that lives only
inside the test.

It then bootstraps the collision **both ways round** and asserts that the winner
flips: with `--stack dotnet-core --stack zz-collide` the synthetic pack wins,
with the flags reversed `dotnet-core` does. One direction alone would pass
without ever testing the claim — which is how the first version of this
assertion was wrong, and how the mutation run caught it.

That chain is the design end to end: `manifest_packs` orders the packs, `block.awk`
appends each new block after the last devkit one, and `.editorconfig` resolves
a conflict by taking the later section. So a stack beats the shared pack it
builds on, and with two stacks **the one named last on the command line wins**.

## What the sync check asserts

`check-sync.sh` covers the other script, `collect.sh`, and builds its own world
to do it: a clone of this repository as a mutable *upstream*, and a sample
repository bootstrapped **from that clone**. Both sides have to start from the
same content or the three hashes never line up.

It then provokes one situation at a time and compares the columns `collect.sh`
prints: an untouched file; a change upstream with the repository clean; a local
edit with upstream clean; both sides changed; a block target whose marker was
deleted; a template that moved on upstream; a template that is gone; a template
the project moved, first without and then with its lock entry updated, next to
a managed file whose lock `path` was edited the same way and must not move; the
two kinds of orphan; and a managed file one pack puts into a directory another
pack ships whole, which is installed and must not be reported as an orphan.

Every special value is asserted against its own baseline first — that an intact
block reports a hash and not `no-marker`, that a present template reports
`owned` and not `missing`. Without that, the interesting assertions would pass
just as happily against a `collect.sh` that printed those words for everything.

The clone is of committed state, so an uncommitted change in the working tree is
invisible to it. That is deliberate: a consumer syncs against what was pushed.
The one exception is `collect.sh` itself, which runs from the working tree —
otherwise a change to the script under test would only be tested once it was
already committed.

## What the markdown check asserts

`check-markdown-gates.sh` covers the three gates the `markdown` pack ships.
They are the one piece of shipped logic this repository does not run on itself
— it has no stack — so the script bootstraps a throwaway repository with
`--stack markdown` and drives each gate **both red and green**: a broken link,
a document missing from the index, a subdirectory the parent index does not
reach, a second H1, a skipped heading level.

Bootstrapping rather than copying the template into place is the point. A
manifest entry that never arrives would leave every assertion below it testing
a file that is not there.

Three of the assertions are about what the gates must *not* report, and they
carry as much weight as the red ones: an external URL that is dead is none of
the gate's business, a hash inside a fenced code block is not a heading, and a
file with no heading at all is a fragment — `CLAUDE.md` is one line long and
has no H1, so a gate that demanded one would turn every freshly bootstrapped
repository red on the day it was created. That happened, and the first
assertion in the script is the one that caught it.

The same repository drives the runner itself: three gates named on one command
line each run and end in `GATES: all green`, a failing one among them still
lets the others run and exits 1, and an unknown name is refused before any gate
runs. The runner's `main()` is the same in every stack template and in
devkit's own `.devkit/gates.sh`, and `check-sample-repo.sh` asserts that it
stays so — which is what lets this one pack stand for all of them.

## What the node check asserts

`check-node-gates.sh` does for the `node-tooling` pack what the markdown check
does for its pack: it bootstraps a throwaway repository with
`--stack node-tooling` and drives `pins` and `lockfile` **both red and green**
— a caret, a tilde, a tag and a Git reference rejected in each dependency
section, an exact and a prerelease version accepted, a range in
`peerDependencies` left alone, and a lock file that is missing or lacks a
dependency rejected with npm's own message.

It needs node and npm, the only place devkit does, and no network: no case
installs a package. `test` runs the project's own tests and `vulnerabilities`
needs Docker, so neither is driven here; the vulnerability script is asserted
on its own in `check-sample-repo.sh`, and what a `--stack node-tooling`
bootstrap writes is asserted there too.

## What it cannot prove

**Whether the rules reach a session.** The assertions prove the import lines are
on disk and spelled as imports. Whether Claude Code pulls them into context is
only answerable by opening a session in the bootstrapped repository and asking
for something that is written nowhere but `AGENTS.core.md`. Do that by hand
after the script is green — it is the one check that matters most and the one
no script can make.

**Whether `/devkit-sync` judges right.** `collect.sh` decides nothing by
design: it prints `upstream` and `installed`, and the agent reads
`devkit.lock.json` alongside and decides. `check-sync.sh` asserts the input to
that judgement, never the judgement. Two of the cases have no mechanical
signature at all and are walked by hand:

1. **A wording change against a changed rule.** Both produce the identical
   signature — *changed upstream, clean here*. What separates them is the
   content of the diff, which is where `devkit-sync/SKILL.md` says *"read the
   actual diff"*. Provoke it by editing a rule document in a local devkit
   checkout twice: once fixing a typo, once adding a sentence that binds. Run
   `/devkit-sync` in a bootstrapped repository against that checkout. The first
   must be applied silently and shown in the collected diff; the second must be
   put to you as a question.
2. **A new core rule that contradicts a project rule.** Every hash matches, so
   nothing in the report points at it. Add a rule to `AGENTS.core.md` that the
   sample repository's own `AGENTS.md` already decides differently, and run the
   sync: it has to notice by reading the two documents against each other, and
   present the conflict.

Both also cover the deviations machinery: record one, run the sync again and the
question must not come back; then change that rule upstream and it must, saying
why.
