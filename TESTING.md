# Testing VercelAgent

How `vercel` is tested: its own suite on recorded CLI answers, a gated run against a stand-in CLI and server, a gated
install of a real runner, and a gated run against the real Vercel, each logged below with what came out. The suite
never reaches Vercel and never runs the real CLI: it reads answers recorded on 2026-12-05 from a stand-in
(`Tests/Fixtures/vercel`), about a made-up person (`mara`), team (`tidewater`) and site (`tidewater-site`). The setup
and the sign-in run on two small stand-ins of its own (`Tests/Fixtures/standin`: a `vercel` whose `login` prints a
page and a code and waits, and an `npm` whose install copies it onto the PATH). No real login, token or account is
touched by any of it.

## The suite

```
swift test                                                              # the core on recorded answers, the agent through the roster
VERCEL_STAND=/abs/path/to/stand swift test --filter VercelStandTests    # the real agent, a stand-in CLI and a local server (gated, under a minute)
VERCEL_BUILD=1 swift test --filter VercelBuildTests                     # installed with Granite's AgentInstaller, called over the wire (gated)
VERCEL_LIVE=1 swift test --filter VercelLiveTests                       # the real Vercel: it makes one project and leaves it (gated; see below)
```

197 tests: 172 in `VercelCoreTests`, 22 in `VercelAgentTests`, and the three gated ones, skipped unless asked for.
Granite is pinned at 37777b7 (`Package.resolved`; `Package.swift` follows `main`), the Granite whose declared actions
the agent is held to.

What it pins:

- **The CLI's answers** (`CLITests`): each JSON shape read as the CLI writes it (`whoami`, `ls`, `inspect`, the two
  kinds of log, `env ls`, `redeploy`, `deploy`, `promote`, `link`, a project); a failed deployment's `inspect` read
  though the CLI exits 1; an address with and without its scheme; nobody signed in, an unknown project, a flag the
  CLI does not know and the network, each as the refusal it is; every call carrying `--non-interactive`; `vercel` on
  the PATH before `npx --yes vercel@latest`, and neither as `device`; the `device` refusals naming `setup` and the
  `reach` refusal naming `login`.
- **Setup** (`SetupTests`): the CLI already there, installed nothing; none there, `npm i -g vercel` found by its name
  and read back by `--version`; one older than 68 updated with `npm i -g vercel@latest`, and an update that leaves the
  old one first said as a problem; a CLI npm put off the PATH found in `npm prefix -g` and said (`path`), its calls
  through npx; no npm as `device` naming `brew install node`; npm that may not write its folder as `device`; the
  registry out of reach, and an install that gives no answer, as `reach`; refused where nothing may change, with its
  plan step.
- **Login** (`LoginTests`), the sign-in started by a fake that starts nothing: signed in already, nothing started and
  nothing made (a sign-in is a look: it says `did` and `login`, never `made` or `expected`);
  nobody signed in, the sign-in started in the agent's own folder (never the project's), its page and code answered at
  once as a `signin` interaction without a wait, and kept; through npx the same; no CLI as `device` naming `setup`; a
  second call answering the same sign-in; the person's approval read back by `login` and by any call, the sign-in's
  files gone and a sign-in still running ended; a call refused meanwhile saying where the sign-in waits; a sign-in that
  ended, or one older than its code, started again; one that gives no page in its 45 seconds said as starting, and
  its page answered by the next call; one that cannot start asking for a token (`secret`), one that cannot reach
  Vercel as `reach`; the page read as the CLI prints it with no terminal, with a terminal's links, as a bare host, and
  never from an error's link.
- **The token** (`LoginTests`): with `VERCEL_TOKEN` held, every CLI call carrying it in its environment and in no
  argument, label or input, printed and dumped as `[secret VERCEL_TOKEN]`, and `git` never getting it; `login` on it
  with no sign-in started; a refused token asked for again, and refused as `reach` naming `login` elsewhere; a token
  the CLI says back withheld from the refusal.
- **The sign-in on real processes** (`DetachedLoginTests`, the stand-ins): `login` answering the stand-in's page in
  under ten seconds while it waits; the stand-in alive after the call, in a session and process group of its own, and
  told from another process given its id by its start time; a second call answering the same sign-in; once "approved"
  (a file), the stand-in leaving and `login` reading it back, one sign-in started in all; a stand-in that refuses to
  start asking for a token; a token reaching the stand-in's environment and none of its command lines, and withheld
  when the stand-in says it back; `setup` installing the stand-in with the stand-in npm, then finding it there.
- **The moment** (`PhaseTests`): what a call with no `action` does in each phase and in none; that a named action
  wins; every look allowed where nothing may change; every act refused there as `call` before anything runs, with a
  plan step that repeats the call; the four actions that need the person's words refused without them, and the words
  that let each run; a missing field and a field out of range said by name; each field an action requires refused
  from the one table the agent declares (`VercelAction.required`), and read by the action; an action handed only the
  fields it reads (`whoami` with `limit: 500` answers; `list` with it is refused; an act's plan step repeats only what
  it reads).
- **Every answer against its declaration** (`World.call`): each answer the core's tests get back is held to its
  action's own tables (`VercelOutcome.breaks`): no key it neither gives nor may give, every key it gives, no kind it
  does not make, and for a look no file. The rules Granite holds at the agent's door, here on every action the suite
  runs.
- **The type a name needs** (`EnvRuleTests`): each public prefix as `config`, anything else a secret, development
  always `config`; the targets of one call grouped by type; what a name may be; a value read from an env file's line
  (quotes, `export`), from a whole file, from an environment variable; a file with no such line refused.
- **Routing** (`RoutingTests`): the call's own team and project; the folder's link; the route kept for the folder; the
  project connected to the folder's remote, in any team; two candidates refused with both listed; a project's name in
  two teams; a link that names a project that is gone; what is kept and when; a remote written three ways.
- **Looks** (`LooksTests`): where a site stands, linked and not; the head commit's own deployment; a head not pushed;
  the route with every variable and no value; one deployment by id, by address and by commit; a failed build's log
  and a ready deployment's runtime errors; projects across teams and a project's deployments; usage; whether a domain
  and a folder are on Vercel.
- **The watch** (`WatchTests`), on a clock the test owns: queued, building, ready, with how long it waited; the live
  address and health route asked once it is ready; ready and answering 500, with its runtime error; a health route
  that is not there, asked for and not; a failed build with its log's end; a commit never pushed; a pushed commit
  with no deployment after its window; a limit that runs out; a deployment named outright; a watch made while a
  question gathers its answer saying where the deployment stands at once, and waiting only when the person's words
  ask to be told once it is live.
- **Acts** (`ActsTests`): for each of `link`, `env-set`, `redeploy`, `retrigger`, `deploy`, `promote`, `rollback`,
  `alias` and `env-rm`, the commands run in their order, what the answer says was expected and made, and the problem
  when the read-back does not show it. `link` leaving `.gitignore` and `.env.local` as they were (present, absent,
  CRLF, a link made again), and refusing a project that is not there. `env-set` with the value on standard input and
  in no argument, no note, no answer and no refusal, even when the CLI or the health route echoes it. `deploy` as a
  preview unless the call says production, and never from a folder with no link. `retrigger` taking its commit back
  when the push is refused.
- **Running a process** (`ProcessRunnerTests`): both streams and the status; only the environment given; standard
  input closed, or written once; a process that leaves without reading; one that gives no answer ended at its limit;
  more than a pipe holds read whole; a tool that is not there.
- **The declaration** (`VercelActionsTests`): Granite's `AgentActionCheck` finds nothing in it; each action's name,
  effect, reads, requires, makes, gives and defaults are the run's own (`VercelAction`, `VercelMoment.action`,
  `VercelAction+Declaration`); the fields the tables name are exactly the input's, `action` a choice of exactly the
  actions; the keys the actions give are the answer's own `CodingKeys` and `output` is exactly those, read to their end;
  between them the acts make every declared kind and the looks none; `prefixes` is `EnvRule.publicPrefixes` row for row,
  each `config`; the line a host shows its model is said word for word. Through Granite's door over a real process (a
  recorded `vercel`): a bare call while a plan is written answers `route`, and an `env-rm` its own keys, each held again
  by both checks; an `env-set` with no `name` or `from`, and an `alias` with no `domain`, are refused as `input` with
  no `vercel` on the PATH, so before the run. An answer with another action's key, one missing a key it gives, and a
  sign-in that made something are each refused in so many words.
- **The agent** (`VercelAgentTests`): its record found with nothing listed; the schema a model is shown (fourteen
  fields, none required, `action` a choice); its phases, `internet` and what it keeps; the guide's key sentences; a
  call through the roster answered over a real process (a recorded `vercel` on the PATH); an empty call answered for
  each phase; an acting call refused in a quiet phase; a destructive action needing the ask the host hands over;
  refusal kinds; an acting answer passing Granite's `AgentAnswerCheck`; a look naming no path; the answer one flat
  object; a big answer fitted under the limit; the one secret it declares (`VERCEL_TOKEN`, with where to make one); a
  `signin`, a `secret` and a `setup` answer passing `AgentAnswerCheck` in a quiet phase with the declared secret, the
  `secret` carrying only its own keys, and refused by a check that was not told of it; a token held by the host
  reaching the stand-in CLI through the roster and appearing in no answer, refusal or command line.

## Where the recorded answers come from

`Tests/Fixtures/record.py` drives the stand-in `vercel` through a made-up site's life (a link, three pushes, a build
that fails, a fix, two variables, a redeploy, a preview, a promotion) and writes each answer as
`{command, status, stdout, stderr}`. It rewrites ids, commits and addresses to fixed made-up ones, and addresses to
the forms the real CLI prints (a bare host in `ls` and `inspect`, a scheme only from `deploy`). 49 files.

```
/usr/bin/python3 -I Tests/Fixtures/record.py /abs/path/to/stand
```

The stand-in's shapes were written from the CLI's own source (version 68.6.0) and its `--help` pages. The real CLI
was never run for anything but `--help` and `--version`, so the shapes are read, not observed: the live run below is
what would observe them.

The sign-in is not recorded: `vercel login` needs a person, and no real login is run. What it prints with no terminal
(`Visit <verification_uri_complete>`, the page with its `user_code`) and with one (`Visit <host/path> and enter
<CODE>`) is read from the CLI's own source (68.6.0, its device flow), and the tests hold the agent to both. That the
CLI reads a token from `VERCEL_TOKEN` in its environment is read from the same source.

## Runs on this Mac

### 2026-12-06 · the declaration

`swift test` (at background priority): 197 tests, 194 passed, 3 skipped (the gated ones), 0 failures. Among them
`VercelActionsTests` (7), and every answer `VercelCoreTests` gets back is held to its action's tables.
`VERCEL_BUILD=1 swift test --filter VercelBuildTests`: `testTheInstalledRunnerAnswersOverTheWire` passed in 249
seconds. `VERCEL_STAND` (`VercelStandTests`): passed in 69 seconds. Its last check now reads the stand's state for
the secret only. The stand keeps a value that is not sensitive as itself, as Vercel does for `env pull` and its
builds, so the public variable sits there as the host's own record. The secret is kept only as its hash, and neither
value is in any call, answer, note or kept route.

### 2026-12-06 · the suite, with `setup` and `login`

`swift test` (at background priority): 188 tests, 185 passed, 3 skipped (the gated ones), 0 failures, about 3
seconds. Among them `SetupTests` (10), `LoginTests` (18) and `DetachedLoginTests` (4, real processes on the stand-in
`vercel`, about a second). No stand-in process was left running after it.

### 2026-12-06 · the installed runner (`VERCEL_BUILD`), with the sign-in and a token

`testTheInstalledRunnerAnswersOverTheWire`: passed in 301 seconds (the release build at background priority, beside a
GPU run). Beside the calls of 2026-12-05, on the stand-in `vercel`: `login` with `phase: sourcing` answers with a
`signin` interaction (the page and its code) and keeps the sign-in in the host's folder for the agent; the runner has
answered and gone and the sign-in still runs. Then `login` with `VERCEL_TOKEN` held by the host comes back signed in
`via: token`, with the token in no answer and on no command line.

The same runner called by hand afterwards, one `perform` line on its standard input, with the stand-ins first on an
otherwise bare PATH: `login` started the sign-in and answered with its page; with `approved` written into the
stand-in's state, a second `login` read back `signed-in` (`via: cli`) and the kept files were gone. A held token
answered `whoami`; a token the stand-in does not know made `login` come back with a `secret` interaction naming
`VERCEL_TOKEN`; a command the stand-in answers by saying the token back came back as `[secret VERCEL_TOKEN]`.
`setup` with `phase: sourcing` was refused as `call` with its plan step; with `phase: craft` and the stand-in npm it
installed the CLI, read back 68.6.0 by `--version`, and said (`path`) that the folder it went into is not on the PATH.

### 2026-12-05 · the suite

`swift test`: 149 tests, 146 passed, 3 skipped (the gated ones), 0 failures, under 2 seconds.

### 2026-12-05 · the stand-in (`VERCEL_STAND`)

`testTheAgentLooksAfterASiteOnTheStandIns`: passed in 43 seconds. The real agent, `ProcessRunner` and `URLSession`,
with the stand-in first on the PATH and its server on a local port, in a state folder of its own. One run:

1. `whoami`. A first push from a folder with no link: an empty call in `sourcing` says where it stands, routed by
   the folder's remote, with the head commit's deployment named and no path written.
2. An empty call in `test` watches that push: ready, production, the live address 200, the health route 200 and
   saying the commit it was built from.
3. A build planted to fail, pushed, watched: `failed`, with the log's lines; `logs` reads its last line. The fix
   pushed and watched to ready.
4. In `strategizing`, the empty call gives the route and the variables' names; `env-set` is refused as `call` with
   its plan step.
5. In `craft`, a public name set from `.env.local`: `config`, production built again, the health route naming it.
   Another name from the same file: a secret.
6. `link`: `.vercel/project.json` written, `.gitignore` and `.env.local` exactly as they were.
7. `deploy` makes a preview, asked at its own address. `promote` is refused without the person's words, and with
   them production is read back serving it.
8. Neither value is in any answer or refusal, any note, the stand-in's log of every call, its state, or the kept
   routes.

### 2026-12-05 · the installed runner (`VERCEL_BUILD`)

`testTheInstalledRunnerAnswersOverTheWire`: passed in 21 seconds. Granite's `AgentInstaller` builds a copy of the
package into a shelf in a temporary folder; `--describe` answers `vercel` with its four phases and `internet`. Over
the wire, with a recorded `vercel` on the runner's PATH: `whoami` answers; an empty call with `phase: strategizing`
answers the route with each variable's type and keeps it in the host's folder; `deploy` with `phase: strategizing`
comes back refused as `call` with its plan step; with no CLI and no npx on the PATH, a call comes back refused as
`device` with the install line.

### The real Vercel (`VERCEL_LIVE`): run once

*2026-12-05*, CLI 68 through `npx`: passed in 24 s. As whoever is signed in to the CLI it made one project,
`craft-parity-<stamp>`, linked a one-file folder to it (the folder got `.vercel` and a one-line `.gitignore`, and no
`.env.local`), deployed the file, watched the deployment to ready, asked its address (200), inspected it and read
where the folder stands. It deleted nothing: it printed the project's name and the line that removes it
(`vercel project rm craft-parity-<stamp> --scope <team>`). `VERCEL_LIVE_TEAM` says which team when the person has
several. It is skipped, and says why, when nobody is signed in.

What that run showed: the call asked for a preview and Vercel made the project's first deployment production, at the
project's public address. The agent said so as a problem, after the fact. `deploy` now refuses a preview of a
project with no production deployment before the CLI runs, and the first deployment is made only by a call that
says `production: true`. The live test was rewritten to that rule (the refusal, then `production: true`) and has
not been run again in that form: a second run makes a second public project.

Seen in that run: `whoami`, `link --yes --project` for a new project, `deploy`, `inspect`, the project record and
`ls`. Still read from the CLI's source and not seen: `env`, `redeploy`, `promote`, `rollback`, `alias`, `logs`, and
what `link --yes` answers for a project in another team.

## What past sessions asked of Vercel

The inventory of Vercel commands in past sessions on this Mac, by count only (the commands themselves are the
person's and stay there): 43 commands in 4 sessions, 23 shapes. Mapped to the agent's actions, 38 of 38 are
reproduced (100%); 5 were `--help` and `--version`, which are not the agent's.

| Action | Commands |
|---|---|
| `status` | 8 |
| `inspect` | 8 |
| `env` | 4 |
| `usage` | 4 |
| `env-set` | 3 |
| `watch` | 3 |
| `logs` | 2 |
| `list` | 2 |
| `redeploy` | 2 |
| `whoami` | 1 |
| `link` | 1 |

"Reproduced" means an action runs that command's shape and answers what it was run for. It is a count of coverage,
not a run: no past session was replayed.
