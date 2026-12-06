# VercelAgent

Look after a site on Vercel from Craft. Ask whether the last push is live, why a build failed, or for a variable to
be set, and `vercel` does it with Vercel's own CLI and reads back what it did. The model can call it on its own in
any phase of a turn: it says where the site stands in a question, gives the route while a plan is written, and watches
the deployment to its end when the work is checked.

## What you can ask

```
Is the last push live yet?
Why did the deploy fail?
You have Vercel CLI access: do the NEXT_PUBLIC_API_URL step from .env.example, then make sure it's live.
$vercel link this folder to tidewater-site and deploy a preview
$vercel is tidewater-site.example on Vercel?
Looks good, promote the preview to production.
```

You do not have to name it. `vercel` lists all four phases of a turn (sourcing, strategizing, craft, test), so Craft's
model may call it when a request is about a site on Vercel.

## What you get

- **Going live, checked.** On Vercel, going live is a push. `watch` follows the commit's deployment until it is ready
  or failed, then asks the live address and its health route from outside, as a visitor would. A deployment that is
  ready while its address answers 500 is said to be not live, with the runtime error from its log.
- **A failed build's own words.** The end of the build log, and whether the fix is in the code or a `redeploy` (a
  fetch that timed out).
- **Variables without their values.** `env` lists names, types and targets. `env-set` reads the value on your Mac
  from a file or an environment variable you name, hands it to the CLI unseen, picks the type the name needs, then
  rebuilds production and checks the health route. A value is never in a call, a note, a refusal or an answer.
- **The type a name needs.** A name with a public prefix (`NEXT_PUBLIC_`, `VITE_`, `PUBLIC_` and the like) is compiled
  into the pages a visitor loads, so Vercel refuses it as a secret: it is stored as `config`. Everything else is a
  secret. The rule lives in the agent, so every project has it.
- **A link that leaves your files alone.** `vercel link` writes a token line into `.env.local` and `.env*` into
  `.gitignore`. `link` puts both back as they were, and never makes a project you did not ask for.
- **Previews by default.** `deploy` sends the folder as a preview; production only when the call says so. Vercel
  makes a project's first deployment production whatever it is told, so that first one is refused as a preview
  and made only when the call says `production: true`.
- **Your word for what cannot be taken back.** `promote`, `rollback`, pointing a domain and removing a variable run
  only when your own request asks for it. A model cannot decide it for you.
- **Every act read back.** An acting answer says what was asked for, what Vercel shows was made, and what could only
  be done in part.
- **The right work for the moment.** In a question or while a plan is written it only looks. An acting call made
  there is refused with the plan step that would do it.

## What it can do

| Looks (any phase) | |
|---|---|
| `whoami` | who is signed in, and their teams |
| `status` | the folder's project, its latest deployments, the head commit's deployment, what the live address answers |
| `route` | the team and project and why, each variable's name, type and targets, whether a push deploys |
| `watch` | a commit's deployment until it is ready or failed, then the live address and a health route |
| `inspect` | one deployment: its state, its commit, each function's size |
| `logs` | a failed build's log, or a ready deployment's runtime errors |
| `env` | variables by name, type and targets; never a value |
| `list` | the projects of your teams; with a project, its deployments |
| `usage` | deployments and function sizes by project |
| `hosting` | whether a domain or this folder is on Vercel |

| Acts (while the work is done or checked) | |
|---|---|
| `link` | connects the folder to a project, and puts `.gitignore` and `.env.local` back |
| `env-set` | sets a variable from a file or the environment, then redeploys production and checks the health route |
| `redeploy` | builds a deployment again and watches it |
| `retrigger` | pushes an empty commit when a push made no deployment, and watches it |
| `deploy` | sends the folder as a preview; production with `production: true` |
| `promote`, `rollback`, `alias`, `env-rm` | only on your own words |

| This Mac's CLI | |
|---|---|
| `setup` | installs Vercel's CLI with npm, or updates an old one, and reads back its version (while the work is done or checked) |
| `login` | says who is signed in, or starts Vercel's sign-in and shows you the page to approve it (any phase) |

## How it works

- **Vercel's own CLI, your own login.** It runs `vercel` when that is on your PATH and `npx --yes vercel@latest`
  otherwise, always non-interactive, each call under a time limit. It uses the CLI's login, or a Vercel token you
  enter into the host as `VERCEL_TOKEN`, which reaches the CLI's environment and nothing else: never a call, an answer,
  a note or a file. It never asks for a token in the chat.
- **It sets itself up.** With no CLI, `setup` installs it with npm (Node.js is yours to install). With nobody signed
  in, `login` starts Vercel's sign-in and answers at once with the page you open to approve it; the next call reads it
  back. When the sign-in cannot start, it asks you for a token by name, and the host takes it.
- **It routes itself.** The team and project come from the call, else the folder's link (`.vercel/project.json`),
  else the route it kept for the folder, else the project connected to the folder's repository. When two fit it lists
  them and stops; it never guesses.
- **It remembers the route, nothing else.** Which team and project a folder's calls went to is kept in the agent's own
  folder on your Mac, by name, and while a sign-in it started waits for you, that sign-in's page and output. Nothing is
  written into your project except a link you asked for.
- **Refusals that name their fix.** No CLI: `setup`, or what to install. Not signed in: `login`. Vercel out of reach:
  try again. A call it cannot honour: what to change.
- **It says what each action does, as data.** Each action is declared to the host from the agent's own tables: whether
  it only looks or changes something, the phase it is the default in, the fields it reads and requires, what it makes
  and the keys its answer gives, and the prefixes that make a variable public. The host shows that to its model, and
  every answer is held to it.
- **Online only.** `vercel` says it needs the internet. While your Mac is offline Craft leaves it out of the turn.

## Get it

In Craft, install Vercel from the Agent Store, or run
`craft agents add https://github.com/rao-craft/VercelAgent.git`, then ask about your site or say `$vercel`. It's free.

## Requirements

- A Mac on macOS 26 or later.
- Node.js. The agent installs Vercel's CLI itself (`setup`, `npm i -g vercel`), version 68 or later.
- Signed in with `vercel login`, which the agent starts for you (`login`), or a Vercel token you enter into the host.
  The agent never stores a token: the host does.
- A network connection.
- Calling it without `$vercel` in a question or while a plan is written needs a Craft whose engine reads an agent's
  phases.
- MIT licensed.

## For developers

What a call takes and answers, each action step by step, and how it is tested are in the
[reference](Docs/Reference.md). The machinery is a library of its own, `VercelCore` (no Granite), with every process
and every request behind a small protocol, so it can be lifted into anything else. The agent standard it follows is
[Schema/Vercel.md](Schema/Vercel.md), and how it is tested is [TESTING.md](TESTING.md).
