# craft-agent/1 · vercel

Looks after a site on Vercel, in any phase: it says where the site stands and whether the last push is live, watches a commit's deployment until it is ready or failed and then asks the live address and its health route, reads a failed build's log, sets a variable from a file with the type its name needs (never a value in a call), links, redeploys and deploys a preview, and promotes, rolls back, points a domain or removes a variable only when you asked for it. It installs Vercel's CLI and starts its sign-in itself.

vercel's copy of Craft's agent standard (`craft-agent/1`, Craft's `Schema/Agent.md`), written by
`craft agents schema vercel` from its record. Everything above **Changes** is written again each time; Changes is
vercel's own log.

| File | What it holds |
| --- | --- |
| [`vercel.input.schema.json`](vercel.input.schema.json) | What it takes, as JSON Schema |
| [`vercel.answer.schema.json`](vercel.answer.schema.json) | What it answers: `granite-answer/1` with its own kinds |

## What it takes

| Field | Required | What it is |
| --- | --- | --- |
| `action` | no | what to do; left out, the phase chooses (where the site stands, the route for a plan, or the watch). Looks: `whoami`, `status`, `route`, `watch`, `inspect`, `logs`, `env`, `list`, `usage`, `hosting`. Acts: `link`, `env-set`, `redeploy`, `retrigger`, `deploy`. Only on the person's own words: `promote`, `rollback`, `alias`, `env-rm`. This Mac's CLI: `setup` installs it (an act), `login` says who is signed in or starts the sign-in (any phase) |
| `project` | no | the Vercel project by name; left out, the folder's own (its link, the route kept for it, or the project connected to its repository). With `list`, the project whose deployments are listed |
| `team` | no | the team's slug, when the project's name is in more than one team or a new project is made; left out, the project's own team |
| `commit` | no | a commit of the folder's repository, full or short, for `watch`, `inspect`, `logs`, `redeploy` or `list`; left out, the head commit |
| `deployment` | no | one deployment by its id (`dpl_…`) or its address, for `watch`, `inspect`, `logs`, `redeploy`, `promote`, `rollback` and `alias`; left out, the commit's |
| `name` | no | the variable's name for `env-set` and `env-rm`, as the code reads it (`NEXT_PUBLIC_API_URL`); never its value |
| `targets` | no | where `env-set` sets the variable or `env-rm` removes it: any of `production`, `preview`, `development`; left out, `env-set` sets production and preview and `env-rm` removes it everywhere |
| `from` | no | where `env-set` reads the value: a file in the folder (an env file's `NAME=` line, else the file's whole text) or the name of an environment variable; the value itself is never written in a call |
| `production` | no | true makes `deploy` or `redeploy` a production deployment, and makes `list` show production only; left out, `deploy` is a preview |
| `path` | no | the health route asked once a deployment is ready, `/api/health` when left out; its status and first words come back in `live.health` |
| `domain` | no | a domain: `hosting` says whether it is on Vercel, `alias` points it at `deployment` |
| `limit` | no | how many to answer, 1 to 100: deployments, projects or log lines |
| `seconds` | no | how long `watch` waits for a deployment to end, 5 to 3600; 600 when left out |
| `create` | no | true lets `link` make the project when the team has none by that name; left out, a missing project is refused with the names that are there |

`directory` is filled by Craft with the project folder. The person's request and the host's model are offered
beside the call, never in it.

## What it keeps

Its routes: which team and project each folder's calls went to, so a folder routed once is not asked about again; and while a sign-in it started waits for you, that sign-in's page, code and the CLI's output, gone once you are signed in. Names only, never a token, on this Mac only (`keeps`): in the folder Craft keeps for it,
`~/.rao/apps/craft/agent-support/VercelAgent/`, handed over as `host.support` and kept across calls, updates, rebuilds
and removal.

## Where it is available

Craft's model may call it on its own choice in: `sourcing`, `strategizing`, `craft`, `test` (`phases`). The person's `$vercel`
runs it in a question whatever it lists. Each call is handed the phase it was made in (`host.phase`), and does
what matters there.
A call made in `sourcing` or `strategizing` changes nothing: no file in the project's folder, nothing outside this Mac.

It requires the internet (`internet`) (`requires`): while that does not hold, Craft leaves it out of the turn
and tells a call to it why.

## What it makes

| Kind | What | Into | Never |
| --- | --- | --- | --- |
| `link` | the folder's link to a Vercel project, which its later calls and the CLI go by | `.vercel/*`, `.gitignore` | leaves the token line or the `.env*` rule that linking writes, or makes a project the call did not ask for |
| `deployment` | a deployment on Vercel: one built again, the folder sent as a preview, or what production serves |  | production from `deploy` unless the call says so; a promotion or a rollback without the person's own words |
| `env` | a variable on a Vercel project, set by name with the type its name needs, or removed |  | a value in a call, a note or an answer; a removal without the person's own words |
| `commit` | an empty commit pushed on the folder's branch, so Vercel builds a push that made no deployment |  | commits what is staged or edited |
| `alias` | a domain pointed at a deployment |  | without the person's own words |
| `cli` | Vercel's CLI on this Mac, installed or updated with npm and read back by its version |  | installs Node.js, or anything but Vercel's CLI |

## What it answers

A `granite-answer/1` answer (Granite's `Schema/GraniteAgent.md` §4.2): `paths`, `made` against `expected` by kind and
name, `problems` for what it could only do in part, `payloads` for files that keep a standard of their own,
`interactions` for what it asks a client to do with its files (`preview`: Canvas, in Craft), and its own keys beside
them. Craft measures each call by what it made of what it expected.

## How it refuses

With an `AgentRefusal`: a kind and reasons, each with its fix. `input` and `call` are the call's to correct; `build`,
`device`, `reach`, `model` and `host` what stood in the way; `answer` and `parse` its own bug.

## Changes

Each change made to make this agent more precise, dated, with the regime run that measured it and what it
made of what it was asked before and after (`TESTING.md`). Newest first.

### 2026-12-06 · each action declared from the run's own tables

Granite's declared actions (`actions`, `references`): each of the twenty-one actions with whether it looks or acts,
the phase it is the default in (`status` in sourcing and craft, `route` in strategizing, `watch` in test), the fields it
reads and requires, the kinds it makes and the keys its answer gives always or maybe; and one table, `prefixes`, the
public prefixes `env-set` stores a variable as `config` by, read from `name`. Read off the run: an action is now handed
only the fields it reads, and a missing field is refused from the same table. A sign-in is a look and makes nothing,
so the `login` kind is gone: its answer says `did` and `login`. Every answer is held to the declaration at Granite's
door. Granite 37777b7.

Measured: no declaration problem (`AgentActionCheck`); every answer of the core's 172 tests keeps its action's keys and
kinds; through the door, a bare call while a plan is written answers `route` and an `env-rm` answers its own keys over
a real process, and an `env-set` with no `name` or `from` is refused as `input` before the run. No real login was run.

### 2026-12-06 · it sets its CLI up and signs it in

Two actions about this Mac's CLI. `setup` (an act: craft and test) installs Vercel's CLI with `npm i -g vercel`, or
updates one older than 68 with `npm i -g vercel@latest`, and reads it back by `--version`; with no npm it is refused as
`device`, naming `brew install node`. `login` (any phase) says who is signed in; when nobody is, it starts Vercel's
sign-in (`vercel login`, a device flow) in a session of its own and answers at once with a `signin` interaction, the page
the person opens and the code it shows; a later `login`, or any call, reads it back, and a call refused meanwhile says
where the sign-in waits. A sign-in that cannot start asks for a token instead: a `secret` interaction naming
`VERCEL_TOKEN`, the one secret it declares (`secrets`). A token the host holds rides each CLI call's environment, never
its words, and is withheld from every sentence the call says back. The `device` and `reach` refusals now name `setup`
and `login`. Two kinds: `cli`, `login`. Granite e815472.

Measured: on stand-in CLIs and npm (`Tests/Fixtures/standin`), the sign-in is answered in under a second with its page,
outlives the call in its own session, and is read back once approved; a refused sign-in asks for the token; a token
reaches the CLI's environment and no command line, answer or refusal, even when the CLI says it back; `setup` installs
the CLI and a second call finds it there. Over the wire from an installed runner (`VERCEL_BUILD`), the same sign-in and
token. No real login was run.

### 2026-12-05 · first cut

One tool: `action` and thirteen fields. Ten looks, five acts, and four acts that run only on the person's own words.
It lists all four phases and reads the one a call was made in: with no `action` it says where the site stands
(sourcing, craft), gives the route (strategizing), or watches the head commit's deployment to its end and asks the live
address and its health route (test). Where nothing may change, an acting call is refused with its plan step. A
variable's value is read from a file or the environment by name and passed to the CLI's standard input; a name with a
public prefix is stored as `config`, anything else as a secret. `link` puts back what linking changes in `.gitignore`
and `.env.local`. Every act reads back what it did.

Measured: against the inventory of Vercel commands mined from past sessions on this Mac, its actions reproduce 38 of
38 (5 more were `--help` and `--version`, which are not the agent's). On the stand-in CLI and server
(`VERCEL_STAND`), one run walks a push watched to ready with its live address and health route, a planted failing
build and its log, two variables set from a file with the type each name needs and no value in any output, a link that
leaves `.gitignore` and `.env.local` as they were, a preview, and a promotion refused without the person's words and
done with them. The first regime chain on the second set of goldens is the first measure in Craft.
