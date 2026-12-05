#!/usr/bin/python3 -I
"""Records the CLI outputs the unit tests read, from the stand-in `vercel` (never from Vercel).

    /usr/bin/python3 -I Tests/Fixtures/record.py <path to the stand> [<out folder>]

The stand-in answers in the shapes Vercel's CLI 68 prints. This walks one made-up site through a push, a branch, a
build that fails, a fix, variables, a link, a preview, a promotion and a rollback, and writes each answer as
`vercel/<name>.json`: {"command", "status", "stdout", "stderr"}. Ids, commits and addresses are then rewritten to
fixed made-up ones (`dpl_first`, `1111…`, `tidewater-site-first-tidewater.vercel.app`), so the files do not change
from one recording to the next, and addresses read as Vercel writes them: a bare host from `ls` and `inspect`, with
its scheme from `deploy`.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

STAND = Path(sys.argv[1]).resolve()
OUT = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else Path(__file__).resolve().parent / "vercel"
sys.path.insert(0, str(STAND))
import standenv  # noqa: E402

SECRET = "tide-secret-value-7f3a9c"


def main():
    root = Path(tempfile.mkdtemp(prefix="vercel-fixtures-"))
    state, work, other = root / "state", root / "site", root / "fresh"
    env = standenv.environment(state, base={"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": os.path.expanduser("~")})
    recorded, names = {}, {}
    server = None

    def run(args, cwd=work, stdin=None):
        done = subprocess.run(args, cwd=str(cwd), env=env, input=stdin, capture_output=True, text=True, timeout=60,
                              **({} if stdin is not None else {"stdin": subprocess.DEVNULL}))
        return done.returncode, done.stdout, done.stderr

    def vercel(name, words, scope="tidewater", cwd=work, stdin=None):
        """One call as the agent makes it, kept under `name`."""
        args = ["vercel"] + words + ["--non-interactive", "--no-color"] + (["--scope", scope] if scope else [])
        code, out, err = run(args, cwd=cwd, stdin=stdin)
        if name:
            recorded[name] = {"command": "vercel " + " ".join(words), "status": code, "stdout": out, "stderr": err}
        return code, out, err

    def edit_state(change):
        doc = json.loads((state / "vercel.json").read_text())
        change(doc)
        (state / "vercel.json").write_text(json.dumps(doc, indent=1))

    def push(message, files, branch=None):
        if branch:
            run(["git", "checkout", "-q", "-B", branch])
        for name, text in files.items():
            (work / name).parent.mkdir(parents=True, exist_ok=True)
            (work / name).write_text(text)
        run(["git", "add", "-A"])
        run(["git", "commit", "-q", "-m", message])
        code, out, err = run(["git", "push", "-q", "origin", "HEAD"])
        assert code == 0, err
        return run(["git", "rev-parse", "HEAD"])[1].strip()

    def newest():
        return json.loads(vercel(None, ["ls", "tidewater-site", "--json", "--limit", "1"])[1])["deployments"][0]["id"]

    try:
        work.mkdir(parents=True)
        other.mkdir()
        code, out, err = run(["/usr/bin/python3", "-I", str(STAND / "lib" / "stand_vercel.py"), "seed", str(STAND / "seeds" / "example-vercel.json")])
        assert code == 0, err
        server = subprocess.Popen([str(STAND / "bin" / "_vercel-serve"), "0"], env=env, stdout=subprocess.PIPE, text=True)
        base = server.stdout.readline().strip().split()[-1]

        vercel("whoami", ["whoami", "--json"], scope=None)
        vercel("ls-empty", ["ls", "tidewater-site", "--json", "--limit", "5"])
        vercel("project-empty", ["api", "/v9/projects/tidewater-site", "--raw"])

        run(["git", "init", "-q", "-b", "main"])
        run(["git", "remote", "add", "origin", "https://github.com/tidewater/tidewater-site.git"])
        site = {"public/index.html": "<h1>Tidewater</h1>\n", ".gitignore": "node_modules\n.vercel\n", "package.json": '{"scripts": {"build": "true"}}\n'}
        names[push("First", site)] = "1" * 40
        first = newest()
        names[first] = "dpl_first"
        time.sleep(0.5)
        vercel("inspect-building", ["inspect", first, "--json"])
        time.sleep(2.5)
        vercel("inspect-first", ["inspect", first, "--json"])

        names[push("A feature", {"public/feature.html": "<p>Feature</p>\n"}, branch="feature")] = "2" * 40
        feature = newest()
        names[feature] = "dpl_feature"
        run(["git", "checkout", "-q", "main"])
        names[push("Break the page", {"public/index.html": "<h1>{{BROKEN}}</h1>\n"})] = "3" * 40
        broken = newest()
        names[broken] = "dpl_broken"
        fixed_sha = push("Fix the page", {"public/index.html": "<h1>Tidewater, fixed</h1>\n"})
        names[fixed_sha] = "4" * 40
        fixed = newest()
        names[fixed] = "dpl_fixed"
        time.sleep(3)
        vercel("inspect-feature", ["inspect", feature, "--json"])
        vercel("inspect-broken", ["inspect", broken, "--json"])
        vercel("inspect-broken-logs", ["inspect", broken, "--logs", "--json"])
        vercel("inspect-fixed", ["inspect", fixed, "--json"])
        vercel("ls", ["ls", "tidewater-site", "--json", "--limit", "5"])
        vercel("ls-commit", ["ls", "tidewater-site", "--json", "--limit", "5", "--meta", "githubCommitSha=" + fixed_sha])
        vercel("ls-none", ["ls", "tidewater-site", "--json", "--limit", "5", "--meta", "githubCommitSha=" + "9" * 40])
        vercel("ls-production", ["ls", "tidewater-site", "--json", "--limit", "1", "--environment", "production"])
        vercel("project", ["api", "/v9/projects/tidewater-site", "--raw"])
        vercel("project-missing", ["api", "/v9/projects/tidewater-blog", "--raw"])
        vercel("projects", ["api", "/v9/projects?limit=100", "--raw"])
        vercel("projects-quill", ["api", "/v9/projects?limit=100", "--raw"], scope="quill-press")
        vercel("deployment", ["api", "/v13/deployments/" + fixed, "--raw"])
        vercel("inspect-missing", ["inspect", "dpl_nothing", "--json"])
        vercel("domain", ["domains", "inspect", "tidewater-site.example", "--json"])
        vercel("domain-missing", ["domains", "inspect", "elsewhere.example", "--json"])
        vercel("inspect-domain", ["inspect", "tidewater-site.example", "--json"])
        vercel("inspect-domain-missing", ["inspect", "elsewhere.example", "--json"])

        # Variables: a secret, a public name as config, the refusal the type rule is there to avoid, a removal.
        vercel("env-ls", ["env", "ls", "--json", "--project", "tidewater-site"])
        vercel("env-add-secret", ["env", "add", "API_TOKEN", "--environment", "production,preview", "--type", "secret", "--force", "--yes", "--json",
                                  "--project", "tidewater-site"], stdin=SECRET)
        vercel("env-add-config", ["env", "add", "NEXT_PUBLIC_SITE_NAME", "--environment", "production,preview", "--type", "config", "--force", "--yes",
                                  "--json", "--project", "tidewater-site"], stdin="Tidewater")
        vercel("env-add-public-secret", ["env", "add", "NEXT_PUBLIC_SITE_NAME", "--environment", "production", "--type", "secret", "--force", "--yes",
                                         "--json", "--project", "tidewater-site"], stdin="Tidewater")
        vercel("env-ls-after", ["env", "ls", "--json", "--project", "tidewater-site"])
        vercel("env-rm", ["env", "rm", "API_TOKEN", "--confirm-name", "API_TOKEN", "--json", "--project", "tidewater-site"])
        vercel("env-ls-removed", ["env", "ls", "--json", "--project", "tidewater-site"])

        # A redeploy of what production serves, then its end. A runtime error is planted in it: one route answers 500
        # and the log says why.
        def fault(doc):
            doc["projects"]["tidewater/tidewater-site"]["plan"]["runtimeFault"] = {"path": "/api/report", "message": "Error: EROFS: read-only file system, open '/var/task/data/report.json'"}
        edit_state(fault)
        code, out, err = vercel("redeploy", ["redeploy", fixed, "--environment", "production", "--no-wait", "--json"])
        again = json.loads(out)["deployment"]["id"]
        names[again] = "dpl_again"
        edit_state(lambda doc: doc["projects"]["tidewater/tidewater-site"]["plan"].pop("runtimeFault"))
        time.sleep(3)
        vercel("inspect-again", ["inspect", again, "--json"])
        vercel("project-again", ["api", "/v9/projects/tidewater-site", "--raw"])
        try:
            urllib.request.urlopen(base + "/live/tidewater-site/api/report", timeout=10)
        except urllib.error.HTTPError:
            pass
        vercel("logs", ["logs", "--deployment", again, "--query", "level:error", "--limit", "5", "--json"])
        vercel("logs-none", ["logs", "--deployment", feature, "--query", "level:error", "--limit", "20", "--json"])

        # A fresh folder: linked, sent as a preview, the preview promoted, production rolled back.
        (other / "index.html").write_text("<h1>Preview</h1>\n")
        vercel("link", ["link", "--yes", "--project", "tidewater-site", "--json"], cwd=other)
        recorded["link-files"] = {"command": "what `vercel link` left in the folder", "status": 0, "stderr": "",
                                  "stdout": json.dumps({name: (other / name).read_text() if (other / name).exists() else None
                                                        for name in (".vercel/project.json", ".gitignore", ".env.local")}, indent=1)}
        code, out, err = vercel("deploy", ["deploy", "--yes", "--no-wait", "--json"], cwd=other)
        preview = json.loads(out)["deployment"]["id"]
        names[preview] = "dpl_preview"
        time.sleep(3)
        vercel("inspect-preview", ["inspect", preview, "--json"], cwd=other)
        code, out, err = vercel("promote", ["promote", preview, "--yes", "--json"])
        promoted = json.loads(out)["deployment"]["id"]
        names[promoted] = "dpl_promoted"
        time.sleep(3)
        vercel("inspect-promoted", ["inspect", promoted, "--json"])
        vercel("project-promoted", ["api", "/v9/projects/tidewater-site", "--raw"])
        vercel("rollback", ["rollback", fixed, "--yes", "--json"])
        vercel("inspect-rolled-back", ["inspect", fixed, "--json"])
        vercel("project-rolled-back", ["api", "/v9/projects/tidewater-site", "--raw"])
        vercel("alias-set", ["alias", "set", fixed, "www.tidewater-site.example"])
        vercel("inspect-alias", ["inspect", "www.tidewater-site.example", "--json"])

        # Nobody signed in.
        edit_state(lambda doc: doc.update(signedIn=False))
        vercel("whoami-signed-out", ["whoami", "--json"], scope=None)
        vercel("ls-signed-out", ["ls", "tidewater-site", "--json", "--limit", "5"])

        # Fixed names in place of this run's ids, commits, port and folders.
        port = base.rsplit(":", 1)[1]
        OUT.mkdir(parents=True, exist_ok=True)
        for old in OUT.glob("*.json"):
            old.unlink()
        for name, record in recorded.items():
            text = json.dumps(record, indent=1, ensure_ascii=False)
            scheme = "https://" if name in ("deploy",) else ""
            for was, now in names.items():
                if now.startswith("dpl_"):
                    text = text.replace("http://127.0.0.1:%s/d/%s" % (port, was), "%stidewater-site-%s-tidewater.vercel.app" % (scheme, now[4:]))
                    text = text.replace(was[4:], now[4:])
                else:
                    text = text.replace("Commit: " + was[:7], "Commit: " + now[:7])
                text = text.replace(was, now)
            text = text.replace("http://127.0.0.1:%s/live/tidewater-site" % port, scheme + "tidewater-site.vercel.app")
            text = text.replace(str(other.resolve()), "/Users/mara/tidewater-preview").replace(str(work.resolve()), "/Users/mara/tidewater-site")
            assert "127.0.0.1" not in text and str(root) not in text and SECRET not in text, name
            (OUT / (name + ".json")).write_text(text + "\n")
        print("recorded %d answers into %s" % (len(recorded), OUT))
    finally:
        if server:
            server.terminate()
        shutil.rmtree(root, ignore_errors=True)


if __name__ == "__main__":
    main()
