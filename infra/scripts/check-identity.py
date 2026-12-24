"""Check the GitHub environment subject before requesting a real Azure login."""
import base64
import json
import os
import re
import sys
import urllib.request

AUDIENCE = "hrms-subject-check"


def check_claims(claims, env):
    stage, role = env["STAGE"], env["ROLE"]
    if stage not in ("dev", "prod") or role not in ("preview", "infra", "sql", "release"):
        raise ValueError("Unknown environment")
    name = f"{stage}-{role}"
    repo = env["GITHUB_REPOSITORY"]
    owner, project = repo.split("/")
    owner_id = env["GITHUB_REPOSITORY_OWNER_ID"]
    repo_id = env["GITHUB_REPOSITORY_ID"]
    required = {
        "iss": "https://token.actions.githubusercontent.com",
        "aud": AUDIENCE, "environment": name, "repository": repo,
        "repository_owner_id": owner_id, "repository_id": repo_id,
        "sha": env["GITHUB_SHA"], "ref": "refs/heads/master",
    }
    if any(claims.get(k) != v for k, v in required.items()):
        raise ValueError("Unexpected job context")
    subjects = (f"repo:{repo}:environment:{name}",
                f"repo:{owner}@{owner_id}/{project}@{repo_id}:environment:{name}")
    actual = claims.get("sub")
    if actual not in subjects:
        raise ValueError("Unsupported subject template")
    return actual


def check_review(env, reviews):
    stage, role = env["STAGE"], env["ROLE"]
    if stage != "prod" and role != "infra":
        return
    if env["GITHUB_RUN_ATTEMPT"] != "1":
        raise ValueError("Dispatch a new run for fresh approvals")
    target = f"{stage}-{role}"
    actors = {env["GITHUB_ACTOR"].casefold(), env["GITHUB_TRIGGERING_ACTOR"].casefold()}
    for review in reviews:
        user = review["user"]
        if (review["state"] == "approved" and user["type"] == "User"
                and user["login"].casefold() not in actors
                and any(e["name"] == target for e in review["environments"])):
            return
    raise ValueError("Independent approval for this environment is missing")


def main():
    env = os.environ
    check_review(env, json.load(sys.stdin))
    # A diagnostic audience keeps this token separate from the Azure credential.
    # The Entra exchange in azure/login validates the actual login token.
    url = env["ACTIONS_ID_TOKEN_REQUEST_URL"]
    request = urllib.request.Request(url + ("&" if "?" in url else "?") + "audience=" + AUDIENCE,
                                     headers={"Authorization": "Bearer " + env["ACTIONS_ID_TOKEN_REQUEST_TOKEN"]})
    with urllib.request.urlopen(request, timeout=15) as response:
        payload = json.load(response)["value"].split(".")[1]
    subject = check_claims(json.loads(base64.urlsafe_b64decode(payload + "===")), env)
    print("GitHub environment subject", subject, flush=True)
    if not env.get("EXPECTED_SUBJECT") or env["EXPECTED_SUBJECT"] != subject:
        raise ValueError("OIDC subject mismatch")
    ids = [env[k] for k in ("CLIENT_ID", "TENANT_ID", "SUBSCRIPTION_ID")]
    if not all(re.fullmatch(r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}", v, re.I) for v in ids):
        raise ValueError("Missing identity configuration")


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Login blocked. Check the environment, independent review, subject and identity settings.")
