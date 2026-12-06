# VercelAgent reference

How the `vercel` agent is found, what a call takes and answers, each action step by step, how it sets its CLI up and
signs it in, how it routes, refuses and keeps a value out of sight, and how to test it. What it is for is in the [README](../README.md); the agent standard it
follows is in [Schema/Vercel.md](../Schema/Vercel.md). The machinery is a library of its own, `VercelCore` (no
Granite), so it can be lifted into anything else.

## How an app finds it

VercelAgent is a `GraniteAgentPackage`, and it carries a record in its binary:

```swift
@used @section("__DATA_CONST,__granite")
let vercelRecord: GraniteRoster.Record = { GraniteRoster.record(VercelAgent.self) }
```

In [Craft](https://github.com/riteshpakala/Craft), install it from the Agent Store or with
`craft agents add https://github.com/rao-craft/VercelAgent.git`, then ask about a site or say `$vercel`:

```
Is the last push live yet?
$vercel set NEXT_PUBLIC_API_URL from .env.local and make sure it's live
```

The model writes `{}` or `{"action": "env-set", "name": "NEXT_PUBLIC_API_URL", "from": ".env.local"}`. The folder,
the person's words and the phase of the turn ride the host's offer, never the call.

## Where it is available, and what it needs

```swift
public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
public static let requires: [AgentRequirement] = [.internet]
public static let keeps: String? = "its routes: which team and project each folder's calls went to, …; and while a sign-in it started waits for you, …"
public static let secrets: [AgentSecret] = [token]   // VERCEL_TOKEN: the one secret it may ask the host for
```

- **Every phase.** The host says which phase a call was made in (`context.host.phase`, never a field of the call).
- **It reads the moment.** A call that names no `action` does its phase's work:

| Called in | What it does | The action |
|---|---|---|
| sourcing | Where the site stands: its link, its latest deployments, the head commit's deployment and its state, what the live address answers | `status` |
| strategizing | The route a plan needs: the team and project and why, each variable's name, type and targets, whether a push deploys, what needs the person's word | `route` |
| craft | As in sourcing. An acting call names its `action` | `status` |
| test | The head commit's deployment watched until it is ready or failed, then the live address and its health route; a failed build's log | `watch` |
| none (a script, the runner) | It does as asked; with no `action`, where the site stands | `status` |

- **Where nothing may change, it only looks.** In sourcing and strategizing an acting action is refused as `call`
  before anything is run, with the plan step that would do it:

  > `env-set` changes something, and the turn is still writing its plan, where this agent only looks. Nothing was
  > done. Put it in the plan as a step: "Set NEXT_PUBLIC_API_URL on Vercel for production and preview, redeploy and
  > check the health route: `vercel` with {"action": "env-set", "name": "NEXT_PUBLIC_API_URL", "from":
  > ".env.local"}", then make the call when the plan is carried out.

- **Signing in runs anywhere.** `login` changes nothing of a project, so it runs in every phase: a question whose
  answer needs Vercel has no plan to put a sign-in in. `setup` installs software, so it is an act like the others.
- **The internet.** A host that reads `requires` leaves it out of a turn while the machine is offline.

## What a call takes

| Field | | |
|---|---|---|
| `action` | optional | one of the actions below; left out, the phase chooses |
| `project` | optional | the Vercel project by name; left out, the folder's own. With `list`, the project whose deployments are listed |
| `team` | optional | the team's slug (or id); needed when a project's name is in more than one team, or a new project is made |
| `commit` | optional | a commit of the folder's repository, full or short; left out, the head |
| `deployment` | optional | one deployment by its id (`dpl_…`) or its address |
| `name` | optional | a variable's name, for `env-set` and `env-rm`; never its value |
| `targets` | optional | any of `production`, `preview`, `development`; `env-set` defaults to production and preview |
| `from` | optional | where `env-set` reads the value: a file, or an environment variable's name |
| `production` | optional | `true` makes `deploy` or `redeploy` production, and `list` show production only |
| `path` | optional | the health route asked once a deployment is ready; `/api/health` when left out |
| `domain` | optional | a domain for `hosting` to ask about, or for `alias` to point |
| `limit` | optional | how many deployments, projects or log lines, 1 to 100 |
| `seconds` | optional | how long `watch` waits, 5 to 3600; 600 when left out |
| `create` | optional | `true` lets `link` make a project the team does not have |

There is no field for a value and no field for a token. A token the host holds rides its offer
(`context.host.secret("VERCEL_TOKEN")`), never the call: see [This Mac's CLI](#this-macs-cli-setup-and-login).

## What it declares

Granite's `actions` and `references` (`granite-agent/1`), read off the run's own tables, never a copy beside them:
the action enum the run switches on (`VercelAction`, its effect from `acts`), the phase each is the default in
(`VercelMoment.action`), and the fields each reads and requires, the kinds it makes and the keys its answer gives
(`VercelAction+Declaration`, in the core). A host shows them to its model as data. The runner and the host hold every
answer to them at the one door each call passes, and refuse one that breaks them as `answer`; a call that names an
action and leaves out a field it requires is refused as `input` before anything runs.

The tables are the run's, not a description of it:

- **Reads.** An action is handed only the fields it reads (`VercelRequest.reading`): a field it does not read neither
  steers it nor is refused (`whoami` with `limit: 500` answers who is signed in), and the plan step an acting call
  would be repeats only those fields.
- **Requires.** The run's own refusal of a missing field (`` `env-set` needs `name`: … ``) is made from the same list.
- **Gives.** A key every answer of the action carries is given; one that depends on the folder, the call or the state
  of the project (the route it found, a deployment it watched to its end) may be given. The core's tests hold every
  answer they get back to these lists, and the agent's tests hold answers through Granite's door.

| Action | Effect | Default in | Reads | Requires | Makes | Gives | May give |
|---|---|---|---|---|---|---|---|
| `whoami` | looks | none | no field |  | nothing | `user`, `teams` | `team` |
| `status` | looks | sourcing, craft | `project`, `team`, `path`, `limit` |  | nothing | `user` | `team`, `teams`, `project`, `route`, `linked`, `repository`, `productionBranch`, `branch`, `commit`, `pushed`, `deployment`, `deployments`, `live` |
| `route` | looks | strategizing | `project`, `team` |  | nothing | `user`, `teams`, `needsWord` | `team`, `project`, `route`, `repository`, `productionBranch`, `pushDeploys`, `branch`, `envs` |
| `watch` | looks | test | `project`, `team`, `commit`, `deployment`, `path`, `limit`, `seconds` |  | nothing | `user` | `team`, `project`, `route`, `commit`, `pushed`, `deployment`, `live`, `log`, `waited` |
| `inspect` | looks | none | `project`, `team`, `commit`, `deployment` |  | nothing | `user`, `deployment`, `functions` | `team`, `project`, `route` |
| `logs` | looks | none | `project`, `team`, `commit`, `deployment`, `limit` |  | nothing | `user`, `deployment`, `log` | `team`, `project`, `route` |
| `env` | looks | none | `project`, `team` |  | nothing | `user`, `project`, `envs` | `team`, `route` |
| `list` | looks | none | `project`, `team`, `commit`, `production`, `limit` |  | nothing | `user` | `team`, `teams`, `project`, `route`, `deployments`, `projects` |
| `usage` | looks | none | `project`, `team`, `limit` |  | nothing | `user`, `usage` | `team`, `teams`, `project`, `route` |
| `hosting` | looks | none | `project`, `team`, `domain` |  | nothing | `user`, `hosting` | `team`, `project`, `route` |
| `link` | acts | none | `project`, `team`, `create` |  | link | `did`, `user`, `team`, `project`, `linked` | `route` |
| `env-set` | acts | none | `project`, `team`, `name`, `targets`, `from`, `path`, `limit`, `seconds` | `name`, `from` | env, deployment | `did`, `user`, `project`, `envs` | `team`, `route`, `deployment`, `live`, `log`, `waited` |
| `redeploy` | acts | none | `project`, `team`, `commit`, `deployment`, `production`, `path`, `limit`, `seconds` |  | deployment | `user` | `did`, `team`, `project`, `route`, `deployment`, `live`, `log`, `waited` |
| `retrigger` | acts | none | `project`, `team`, `path`, `limit`, `seconds` |  | commit, deployment | `did`, `user`, `project`, `branch`, `commit`, `pushed` | `team`, `route`, `deployment`, `live`, `log`, `waited` |
| `deploy` | acts | none | `project`, `team`, `production`, `path`, `limit`, `seconds` |  | deployment | `user`, `project` | `did`, `team`, `route`, `deployment`, `live`, `log`, `waited` |
| `promote` | acts | none | `project`, `team`, `commit`, `deployment`, `path`, `limit`, `seconds` |  | deployment | `user` | `did`, `team`, `project`, `route`, `deployment`, `live`, `log`, `waited` |
| `rollback` | acts | none | `project`, `team`, `commit`, `deployment`, `path`, `limit`, `seconds` | `deployment` | deployment | `user` | `did`, `team`, `project`, `route`, `deployment`, `live`, `log`, `waited` |
| `alias` | acts | none | `project`, `team`, `deployment`, `domain` | `domain`, `deployment` | alias | `did`, `user` | `team`, `project`, `route`, `deployment` |
| `env-rm` | acts | none | `project`, `team`, `name`, `targets` | `name` | env | `did`, `user`, `project`, `envs` | `team`, `route` |
| `setup` | acts | none | no field |  | cli |  | `did`, `cli` |
| `login` | looks | none | no field |  | nothing | `did`, `login` | `user`, `team`, `teams` |

`env-set` knows one table, `prefixes`, read from `name`, by prefix: the public prefixes of `EnvRule`, each row giving
`envs` the type `config` for every target (below, [the type is the name's](#a-value-never-rides-a-call)). The line a host
shows its model is the declaration, said by Granite (`AgentActionStatement.line`):

```
Actions, by `action` (left out, the phase's default): whoami (looks; gives user, teams, team?); status (looks; default in sourcing, craft; gives user, team?, …); …; login (looks; gives did, login, user?, team?, teams?). Knows prefixes by prefix, read from `name`, setting envs: NEXT_PUBLIC_, VUE_APP_, …
```

A sign-in is a look: `login` runs in every phase, and a look makes nothing, so its answer says what it did in `did`
and `login`, never in `made` or `expected`.

## The actions

Every call but `setup` and `login` starts with `vercel whoami --json`. When nobody is signed in, nothing else is run,
and the refusal names `login` (and, while a sign-in the agent started waits for the person, the page it waits at).

### Looks: any phase, nothing changed

| Action | What it runs | What it answers |
|---|---|---|
| `whoami` | `whoami --json` | `user`, `team`, `teams` |
| `status` | `api /v9/projects/<p>`, `ls <p> --json`, the folder's git, one request to the live address | `project`, `team`, `route`, `linked`, `repository`, `productionBranch`, `deployments`, `commit`, `branch`, `pushed`, `deployment` (the head's), `live` |
| `route` | `api /v9/projects/<p>`, `env ls --json` | the above without deployments, and `envs`, `pushDeploys`, `needsWord` |
| `watch` | `ls <p> --json --meta <host>CommitSha=<sha>`, then `inspect <d> --json` every 5 seconds; ready: two requests from outside; failed: `inspect <d> --logs --json` | `commit`, `deployment`, `waited`, `live` with `health`, `log`; `problems` |
| `inspect` | `inspect <d> --json` (and `api /v13/deployments/<d>` for the commit of a deployment named by id) | `deployment`, `functions` (path, bytes, regions) |
| `logs` | `inspect <d> --logs --json` for a failed or building deployment; `logs --deployment <d> --query level:error --json` for a ready one | `deployment`, `log` |
| `env` | `env ls --json` | `envs`: `name`, `type` (`config` or `secret`), `targets`, `branch` |
| `list` | `api /v9/projects` in each team; with `project`, `ls <p> --json` | `projects`, or `deployments` |
| `usage` | per project `ls <p> --json --limit 20` and `inspect` of the newest ready production deployment | `usage`: deployments read, ready, failed, production, functions, their bytes, the largest |
| `hosting` | with `domain`: `domains inspect` and `inspect <domain>` in each team, and one request from outside for its `Server`; without: the folder's route | `hosting`: `onVercel`, `team`, `project`, `server`, `why` |

`watch` in full:

1. The commit is the call's `commit`, else the folder's head, made full with git.
2. Its deployment is the newest one Vercel recorded for that commit (`githubCommitSha`, `gitlabCommitSha` or
   `bitbucketCommitSha`, by the folder's remote).
3. None yet: when the commit is on no remote branch, that is said at once (`not-pushed`). Otherwise it is looked for
   every 5 seconds for 90 seconds (or `seconds`, when shorter), then said (`no-deployment`, naming `retrigger`).
4. The deployment is read every 5 seconds until it is no longer queued, initializing or building, or until `seconds`
   have gone (`timeout`).
   Called while the turn gathers its answer (`sourcing`), the watch reads once and answers where the deployment stands:
   one still building, or a push that has not become a deployment yet, is said in `notes` as not live yet, with no
   problem, since in a question that is the answer and waiting is a build's work. It waits as in 3 and 4 only when the
   person's own message asks to be told once it is live ("let me know when", "wait until", "watch", "tell me once";
   not when it says not to wait). The call's `seconds` do not make it wait there: whether waiting is the work is the
   person's to say. Asked "Is the last push live yet?", a turn that watched three times at 300 seconds was cut at 905 s
   with no answer (parity G77, 2026-12-05).
5. Ready: the live address is asked from outside, with no cookies and no login (a production deployment at its first
   alias, a preview at its own address), then the health route. What each answered is in `live`. A status of 400 or
   more at the address, 500 or more at the health route, or 400 or more at a health route the call named, is a
   problem (`live`, `health`). When either answers 500 or more, the deployment's last five runtime errors are read
   into `log`.
6. Failed: the end of the build log is in `log`, and `problems` says `failed` with Vercel's reason.

With `deployment`, steps 1 to 3 are skipped.

### Acts: craft and test only, each read back

| Action | What it does | Read back by |
|---|---|---|
| `link` | Checks the project exists (`api /v9/projects/<p>`); a missing one is refused unless `create: true`. Runs `link --yes --project <p> --json`, then puts `.env.local` back exactly as it was (removes it when it was not there) and takes the `.env*` line it added out of `.gitignore`. The `.vercel` line stays: the link is this Mac's | `.vercel/project.json` naming the project and the team |
| `env-set` | Reads the value (`from`), groups the targets by the type each needs, runs one `env add <name> --environment <targets> --type <type> --force --yes --json` per group with the value on standard input. When production is among the targets: `redeploy <the newest production deployment> --environment production --no-wait --json`, then the watch | `env ls --json` listing the name for every target with its type; the new deployment ready; the health route (`live.health.named`: whether its words hold the name) |
| `redeploy` | The deployment named, else the commit's, else the newest production one: `redeploy <d> --no-wait --json`, then the watch | the new deployment's end |
| `retrigger` | Refused when the head already has a deployment, or was never pushed. Makes an empty commit beside the index (`git commit-tree`, `git update-ref`), pushes the branch, then the watch. A push that is refused takes the commit back | `git ls-remote` against the commit; its deployment's end |
| `deploy` | A linked folder only. `deploy --yes [--prod] --no-wait --json`, then the watch | the deployment's target and end; a target other than the one asked for is a problem (`target`) |
| `promote`, `rollback` | Only a ready deployment. `<verb> <d> --yes --json`; a promoted preview is a new production deployment, which is watched | `api /v9/projects/<p>`: what production serves now |
| `alias` | `alias set <deployment> <domain>` | `inspect <domain> --json` answering that deployment |
| `env-rm` | `env rm <name> --confirm-name <name> --json` (per target when `targets` is given) | `env ls --json` no longer listing it |

An acting answer carries `expected` (what the call asked for), `made` (what the read-back showed) and `problems`.
What is expected and not made is the measure of a call that fell short.

### This Mac's CLI: `setup` and `login`

| Action | Phases | What it does | Read back by |
|---|---|---|---|
| `setup` | craft, test (an act) | With `vercel` on the PATH at 68 or later: nothing (`did: present`). Older: `npm i -g vercel@latest` (`updated`). None: `npm i -g vercel` (`installed`), with 900 seconds for the CLI's native download. No npm: refused as `device`, naming `brew install node` | `vercel --version` of the CLI on the PATH, else of `$(npm prefix -g)/bin/vercel`, said as a `path` problem: calls go through npx until the PATH holds that folder |
| `login` | any | With a token the host holds: `whoami` on it. Otherwise `whoami` on the CLI's own login, and with nobody signed in the CLI's sign-in started on its own and answered with its page | `vercel whoami --json` |

`login` in full:

1. A token the host holds (`VERCEL_TOKEN`): `whoami --json` with the token in the CLI's environment. Signed in:
   `did: signed-in`, `login.via: token`. Refused: a `secret` interaction asks the person for a new one, with a `login`
   problem.
2. Otherwise `whoami --json` on the CLI's own login. Signed in: `did: signed-in`, `login.via: cli`; a sign-in the
   agent started that still runs is ended, and its files go.
3. Nobody signed in, and a sign-in the agent started under 15 minutes ago still running: that one is answered again
   (`did: waiting`). The process is checked by its id and its start time, so another process given the same id is
   never taken for it.
4. Otherwise `vercel login --non-interactive --no-color` is started in a session of its own (`POSIX_SPAWN_SETSID`), in
   the folder the host keeps for the agent, its standard input closed and its output into `login.log` there.
   `login.json` (`vercel-login/1`) keeps its process, when it started and, once given, its page. A host that ends the
   call's process group leaves it running.
5. The call reads `login.log` every quarter second for up to 45 seconds for the page. With no terminal the CLI prints
   `Visit https://…?user_code=CODE`; with one, `Visit <host/path> and enter CODE`; both are read, and a `Learn More`
   link of an error is not taken for a page. Found: answered at once with a `signin` interaction (`url`, `code`),
   `did: started`, while the CLI goes on waiting for the person. Not yet: `did: starting`, and the next `login`
   answers the page.
6. The sign-in left before giving a page: `whoami` again (it may have signed in some other way); else the network is
   a `reach` refusal, and anything else asks for a token instead: a `secret` interaction naming `VERCEL_TOKEN`, with
   the CLI's words in a `login` problem.

The person approves at the page; the CLI saves its own login and leaves. The next call, of any action, reads it back
by its `whoami`, and the sign-in's files go. A call refused meanwhile says where the sign-in waits. The CLI may open
the page in the browser itself, as `vercel login` does in a terminal; the host shows it either way. The page's shape is
read from the CLI's own source (68.6.0): the real `vercel login` was never run.

## The person's own words

`promote`, `rollback`, `alias` and `env-rm` are refused as `call` unless the ask the host hands over
(`context.host.ask`) says so: `promote`; `roll back` or `rollback`; a word for pointing (`alias`, `domain`, `point`)
and the domain itself; a word for removing (`remove`, `delete`, `unset`, `drop`) and the variable's name. A model
writes the call; it does not write what the person asked. The refusal tells the model to say what the action would do
and let the person ask.

## A value never rides a call

- `from` names where the value is. A file in the folder: when it is written as an env file, its `NAME=` line for the
  variable being set (quotes and `export` understood); otherwise its whole text, without one trailing newline. Else
  the name of a variable in the agent's own environment.
- The value goes to the CLI's standard input. It is never an argument, so it is never in a process list.
- `env ls --json` carries the readable value of a `config` variable. The type the agent reads it into has no place for
  a value, so it is dropped as the output is read.
- Every sentence of an answer and of a refusal is passed through a redactor that holds the value, so a CLI or a health
  route that echoes it cannot put it in what is said.
- A token the person entered into the host (`VERCEL_TOKEN`) is handed to the call beside it, by name, and put into each
  CLI call's environment, where the CLI reads it: never an argument, a label, a note, an answer or a file. A command
  printed says `[secret VERCEL_TOKEN]`, and so does every sentence the call answers or refuses with, should the CLI say
  it back; Granite's runner withholds it from the whole answer as well. `git` never gets it.

The type is the name's:

| The name | The target | Stored as |
|---|---|---|
| starts with `NEXT_PUBLIC_`, `VITE_`, `PUBLIC_`, `NUXT_PUBLIC_`, `REACT_APP_`, `VUE_APP_`, `GATSBY_`, `GRIDSOME_`, `STORYBOOK_`, `EXPO_PUBLIC_`, `NG_APP_` or `REDWOOD_ENV_` | any | `config`: Vercel refuses a public name as a secret |
| anything else | `production`, `preview` | `secret` |
| anything else | `development` | `config`: Vercel keeps no secret in development |

## Routing

In this order, stopping at the first that answers:

1. The call's `team` and `project`.
2. The folder's own link, `.vercel/project.json`.
3. The route kept for the folder: `routes.json` in the folder the host keeps for the agent (`host.support`).
4. The project whose connected repository is the folder's remote, looked for in every team.

Two candidates left is a `call` refusal that lists them. A route found by 2 or 4, and the route of an act that did its
work, is kept:

```json
{"format": "vercel-routes/1", "folders": {"/Users/mara/tidewater-site": {"team": "tidewater", "project": "tidewater-site", "at": "2026-12-05T10:00:00Z"}}}
```

## How it runs the CLI

- `vercel` when it is on the PATH the agent was started with, else `npx --yes vercel@latest`. Neither is a path
  written in the agent.
- On the CLI's own login, or with `VERCEL_TOKEN` in each call's environment when the host holds that token.
- Every call carries `--non-interactive --no-color`, and `--scope <team>` once the team is known.
- Standard input is closed, or holds a value and is then closed. Nothing can wait on a prompt.
- Each call has 120 seconds (`deploy` 300, `promote` and `rollback` 240). A call that gives no answer is ended and
  refused as `reach`.

## How it refuses

| Kind | When | The fix it names |
|---|---|---|
| `device` | No `vercel` and no `npx`; a CLI too old for a flag the agent uses; `setup` with no npm, or npm that may not write its folder | call `setup`, or `brew install node` and `npm i -g vercel`; `npm i -g vercel@latest`; `npm config set prefix` |
| `reach` | Nobody signed in; the host's token refused; the network; a call that gave no answer; a push that was refused | call `login` (or `vercel login` in a terminal), or try again |
| `call` | Which team or project (with the candidates); a missing field; an acting call in a quiet phase (with the plan step); an action that needs the person's words; what the CLI itself refused, in its words | the call changed |
| `input` | Through a host: a call that names an action and leaves out a field it requires (`` `env-set` requires `from`: the call left it out ``), refused by Granite before the run; an action that is not one of the agent's | the call changed |
| `answer` | An answer that breaks the declaration: a key its action does not give, one it gives left out, a kind it does not make. The agent's own bug, held by its tests before it ships | none: it is the agent's |

## What an answer looks like

A `VercelResult`: `granite-answer/1`'s keys and the agent's own, flat in one object. A watch that ended ready:

```json
{
  "action": "watch", "user": "mara", "team": "tidewater", "project": "tidewater-site",
  "route": "the folder's own link (.vercel/project.json)",
  "commit": "4444444444444444444444444444444444444444", "waited": 10,
  "deployment": {"id": "dpl_fixed", "state": "READY", "target": "production", "branch": "main",
                 "commit": "4444444444444444444444444444444444444444",
                 "url": "https://tidewater-site-fixed-tidewater.vercel.app",
                 "aliases": ["https://tidewater-site.vercel.app", "https://tidewater-site.example"]},
  "live": {"address": "https://tidewater-site.vercel.app", "status": 200,
           "health": {"path": "/api/health", "status": 200, "says": "{\"ok\": true}"}},
  "notes": ["dpl_fixed (production) is ready after 10 seconds. https://tidewater-site.vercel.app answers 200; /api/health answers 200."],
  "paths": [], "made": [], "expected": [], "problems": []
}
```

An `env-set`:

```json
{
  "action": "env-set", "did": "added",
  "envs": [{"name": "NEXT_PUBLIC_SITE_NAME", "type": "config", "targets": ["production", "preview"]}],
  "expected": [{"kind": "env", "name": "NEXT_PUBLIC_SITE_NAME"}, {"kind": "deployment", "name": "production"}],
  "made": [{"kind": "env", "name": "NEXT_PUBLIC_SITE_NAME", "state": "unchanged"},
           {"kind": "deployment", "name": "production", "state": "unchanged"}],
  "problems": [], "paths": []
}
```

A `login` that started the sign-in:

```json
{
  "action": "login", "did": "started",
  "login": {"state": "waiting", "via": "browser", "url": "https://vercel.com/oauth/device?user_code=WDJB-MJHT",
            "code": "WDJB-MJHT", "started": "2026-12-06T10:00:00Z"},
  "interactions": [{"kind": "signin", "url": "https://vercel.com/oauth/device?user_code=WDJB-MJHT", "code": "WDJB-MJHT",
                    "title": "Sign in to Vercel"}],
  "notes": ["Vercel's sign-in is started: the person opens https://vercel.com/oauth/device?user_code=WDJB-MJHT (it shows the code WDJB-MJHT) and approves it, and the CLI is signed in once they have. Then call again: `login`, or any call, reads it back.",
            "A token works instead: the person enters one into the host as the secret `VERCEL_TOKEN` (made at https://vercel.com/account/tokens), never into the chat."],
  "paths": [], "made": [], "expected": [], "problems": []
}
```

A token asked for (never held):

```json
{"kind": "secret", "name": "VERCEL_TOKEN", "url": "https://vercel.com/account/tokens", "title": "Vercel token",
 "why": "signs Vercel's CLI in as you for this agent's calls, in place of the browser sign-in; it reaches the CLI's environment and nothing else"}
```

`made[].state` is `written`, `rewritten` or `unchanged` for a link (a file), `removed` for a variable taken away, and
`unchanged` for everything made on Vercel or on this Mac (the CLI `setup` installs): the standard's states are about
files, and those have none. `did` says what happened to them. `problems[].kind` is one of `not-pushed`, `no-deployment`,
`timeout`, `failed`, `canceled`, `live`, `health`, `target`, `read-back`, `logs`, `path`, `login`, `trim`.

An answer is kept under 20,000 characters: its longest list is halved until it fits, and `problems` says `trim`.

## The core

`VercelCore` has no Granite. Everything it touches comes in through a protocol:

| Protocol | The real one | What it is for |
|---|---|---|
| `CommandRunning` | `ProcessRunner` | every CLI call and every git call |
| `HTTPChecking` | `URLSessionChecker` | the live address and the health route, asked from outside |
| `VercelClock` | `SystemClock` | the watch's time and its waits |
| `Detaching` | `ProcessDetacher` | the CLI's sign-in, started so that it outlives the call |

```swift
let run = VercelRun.live()
let outcome = try await run.run(VercelRequest(action: .watch, directory: "/Users/mara/tidewater-site"))
```

## Testing

```sh
swift test                                                         # the core on recorded outputs, the agent through the roster
VERCEL_BUILD=1 swift test --filter VercelBuildTests                # installed with Granite's AgentInstaller, called over the wire
VERCEL_STAND=/abs/path/to/stand swift test --filter VercelStandTests   # the real agent against a stand-in CLI and server
VERCEL_LIVE=1 swift test --filter VercelLiveTests                  # the real Vercel: makes one project and leaves it
```

The suite never reaches Vercel. See [TESTING.md](../TESTING.md).
