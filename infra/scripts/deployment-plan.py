"""Recreate the approved Bicep plan without persisting its sensitive payload in Actions."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def fingerprint(env, template, parameters, changes):
    identity = {name: env[name] for name in (
        "GITHUB_REPOSITORY_ID", "GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT", "GITHUB_SHA",
        "TENANT", "SUBSCRIPTION", "STAGE")}
    # Only resource ordering is incidental. Preserve all nested array order and values.
    identity["changes"] = sorted(changes, key=lambda x: (x["resourceId"], x["changeType"]))
    identity["template"] = hashlib.sha256(template).hexdigest()
    identity["parameters"] = hashlib.sha256(parameters).hexdigest()
    return hashlib.sha256(json.dumps(identity, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def require_approval(env, digest):
    if (env.get("ALLOW_APPLY") != "true" or env.get("GITHUB_RUN_ATTEMPT") != "1"
            or not re.fullmatch("[0-9a-f]{64}", digest) or env.get("EXPECTED_DIGEST") != digest):
        raise ValueError("Disabled apply or changed plan")


def summarize(env, digest, changes):
    # Do not write parameter values, provider diagnostics or before/after bodies to the log.
    with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as stream:
        print("## Infrastructure preview", env["STAGE"], file=stream)
        print(f"Commit `{env['GITHUB_SHA']}`  ", file=stream)
        print(f"Plan SHA-256 `{digest}`", file=stream)
        for item in changes:
            label = re.sub(r"[^a-zA-Z0-9_./:@()-]", "?", item["resourceId"])
            print(f"- {item['changeType']} `{label}`", file=stream)
            for delta in item.get("delta") or []:
                path = re.sub(r"[^a-zA-Z0-9_.-]", "?", str(delta.get("path", "")))
                print(f"  - `{path}`", file=stream)
    with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as stream:
        print("digest=" + digest, file=stream)


def run(operation, env):
    stage = env["STAGE"]
    if (stage not in ("dev", "prod") or operation not in ("preview", "apply") or
            env["GITHUB_REF"] != "refs/heads/master" or env["GITHUB_RUN_ATTEMPT"] != "1"):
        raise ValueError("Invalid dispatch")
    if operation == "apply":
        require_approval(env, env.get("EXPECTED_DIGEST", ""))
    if subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != env["GITHUB_SHA"]:
        raise ValueError("Checkout mismatch")
    with tempfile.TemporaryDirectory() as directory:
        template = Path(directory) / "template.json"
        parameters = Path(directory) / "parameters.json"
        for verb, src, dst in (("build", "infra/main.bicep", template),
                               ("build-params", f"infra/main.{stage}.bicepparam", parameters)):
            subprocess.run(["bicep", verb, src, "--outfile", str(dst)], check=True)
        args = ["--subscription", env["SUBSCRIPTION"], "--name", f"hrms-{stage}",
                "--resource-group", f"rg-hrms-{stage}-cin", "--template-file", str(template),
                "--parameters", "@" + str(parameters), "--only-show-errors"]
        # Never stream Azure response bodies (including error messages) into workflow logs.
        raw = subprocess.check_output(["az", "deployment", "group", "what-if", *args,
               "--validation-level", "ProviderNoRbac", "--result-format", "FullResourcePayloads",
               "--no-pretty-print", "--output", "json"], stderr=subprocess.PIPE)
        result = json.loads(raw)
        changes = result["changes"]
        if (result.get("error") or result.get("status", "Succeeded") != "Succeeded" or
                not isinstance(changes, list) or any(c["changeType"] not in
                {"Create", "Modify", "Delete", "Ignore", "NoChange", "Deploy"} for c in changes)):
            raise ValueError("Incomplete what-if")
        digest = fingerprint(env, template.read_bytes(), parameters.read_bytes(), changes)
        if operation == "preview":
            summarize(env, digest, changes)
            return
        require_approval(env, digest)
        subprocess.run(["az", "deployment", "group", "create", *args, "--output", "none"],
                       check=True, stderr=subprocess.PIPE)


if __name__ == "__main__":
    try:
        run(sys.argv[1], os.environ)
    except Exception:
        sys.exit("Infrastructure operation failed. Check authorization and provider status privately. "
                 "If the preview changed, dispatch a new run for review.")
