# craft-agent/1 · vercel

Looks after a site on Vercel, in any phase: it says where the site stands and whether the last push is live, watches a commit's deployment until it is ready or failed and then asks the live address and its health route, reads a failed build's log, sets a variable from a file with the type its name needs (never a value in a call), links, redeploys and deploys a preview, and promotes, rolls back, points a domain or removes a variable only when you asked for it.

vercel's copy of Craft's agent standard (`craft-agent/1`, Craft's `Schema/Agent.md`). This copy was written by hand
from the agent's record, in the shape `craft agents schema vercel` writes. That command writes everything above
**Changes** again, with the two JSON Schema files beside it (`vercel.input.schema.json`,
`vercel.answer.schema.json`), once the agent is installed. Changes is vercel's own log.

## What it takes

| Field | Required | What it is |
| --- | --- | --- |
| `action` | no | what to do; left out, the phase chooses (where the site stands, the route for a plan, or the watch). Looks: `whoami`, `status`, `route`, `watch`, `inspect`, `logs`, `env`, `list`, `usage`, `hosting`. Acts: `link`, `env-set`, `redeploy`, `retrigger`, `deploy`. Only on the person's own words: `promote`, `rollback`, `alias`, `env-rm` |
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

The project folder, the person's request and the phase of the turn are offered beside the call, never in it.

## What it keeps

Its routes: which team and project each folder's calls went to, so a folder routed once is not asked about again; names only, nothing of your login, on this Mac only (`keeps`): in the folder Craft keeps for it,
`~/.rao/apps/craft/agent-support/VercelAgent/`, handed over as `host.support` and kept across calls, updates, rebuilds
and removal. One file, `routes.json` (`vercel-routes/1`).

## Where it is available

Craft's model may call it on its own choice in: `sourcing`, `strategizing`, `craft`, `test` (`phases`). The person's
`$vercel` runs it in a question whatever it lists. Each call is handed the phase it was made in (`host.phase`), and
does what matters there.
A call made in `sourcing` or `strategizing` changes nothing: no file in the project's folder, nothing on Vercel. An
acting action named there is refused as `call`, with the plan step that would do it.

It requires the internet (`internet`) (`requires`): while that does not hold, Craft leaves it out of the turn
and tells a call to it why.

## What it makes

| Kind | What it is | Into | Never |
| --- | --- | --- | --- |
| `link` | the folder's link to a Vercel project, which its later calls and the CLI go by | `.vercel/*`, `.gitignore` | leaves the token line or the `.env*` rule that linking writes, or makes a project the call did not ask for |
| `deployment` | a deployment on Vercel: one built again, the folder sent as a preview, or what production serves | on Vercel | production from `deploy` unless the call says so; a promotion or a rollback without the person's own words |
| `env` | a variable on a Vercel project, set by name with the type its name needs, or removed | on Vercel | a value in a call, a note or an answer; a removal without the person's own words |
| `commit` | an empty commit pushed on the folder's branch, so Vercel builds a push that made no deployment | the folder's git | commits what is staged or edited |
| `alias` | a domain pointed at a deployment | on Vercel | without the person's own words |

## What it answers

A `granite-answer/1` answer (Granite's `Schema/GraniteAgent.md` §4.2): `paths`, `made` against `expected` by kind and
name, `problems` for what it could only do in part, and its own keys beside them: `action`, `did`, `user`, `team`,
`teams`, `project`, `route`, `linked`, `repository`, `productionBranch`, `pushDeploys`, `branch`, `commit`, `pushed`,
`deployment`, `deployments`, `live`, `envs`, `projects`, `functions`, `usage`, `hosting`, `log`, `needsWord`,
`waited`. Only what the action found is said. Craft measures each call by what it made of what it expected.

A thing made on Vercel has no file, so its `made` item carries no `path` and the state `unchanged`; `did` says what
happened to it (`added`, `replaced`, `removed`, `redeployed`, `retriggered`, `deployed`, `promoted`, `rolled-back`,
`aliased`, `linked`).

## How it refuses

With an `AgentRefusal`: a kind and reasons, each with its fix. `call` is the call's to correct: which team or project
(with the candidates), a missing field, an acting call where nothing may change (with its plan step), an action that
needs the person's own words. `device`: no CLI and no npx, with the install line. `reach`: nobody signed in (with
`vercel login`), the network, a call that gave no answer in its time. `input` is Granite's, for a call that is not the
schema's.

## Changes

Each change made to make this agent more precise, dated, with the regime run that measured it and what it
made of what it was asked before and after (`TESTING.md`). Newest first.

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
