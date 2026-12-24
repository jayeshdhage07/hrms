"""Offline guard tests. All git, Bicep, Azure and OIDC calls use synthetic inputs."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


def load(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).resolve().parents[1] / "scripts" / (name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


identity = load("check-identity")
plan = load("deployment-plan")


class IdentityTests(unittest.TestCase):
    def setUp(self):
        self.env = dict(STAGE="prod", ROLE="sql", GITHUB_REPOSITORY="team/hrms",
                        GITHUB_REPOSITORY_OWNER_ID="11", GITHUB_REPOSITORY_ID="22",
                        GITHUB_SHA="abc", GITHUB_RUN_ATTEMPT="1", GITHUB_ACTOR="maker",
                        GITHUB_TRIGGERING_ACTOR="maker")
        self.claims = dict(iss="https://token.actions.githubusercontent.com",
                           aud=identity.AUDIENCE, repository="team/hrms", environment="prod-sql",
                           repository_owner_id="11", repository_id="22", sha="abc", ref="refs/heads/master")
        self.review = dict(state="approved", user=dict(login="checker", type="User"),
                           environments=[dict(name="prod-sql")])

    def test_both_subject_formats(self):
        for repo in ("team/hrms", "team@11/hrms@22"):
            subject = f"repo:{repo}:environment:prod-sql"
            self.assertEqual(subject, identity.check_claims(dict(self.claims, sub=subject), self.env))

    def test_reject_cross_role_repo_stage_and_branch(self):
        subject = "repo:team/hrms:environment:prod-sql"
        for change in (dict(sub=subject.replace("sql", "infra")), dict(repository_id="55"),
                       dict(environment="dev-sql"), dict(ref="refs/heads/topic"), dict(sha="def")):
            with self.subTest(change=change), self.assertRaises(ValueError):
                identity.check_claims(dict(self.claims, sub=subject) | change, self.env)

    def test_independent_exact_environment_approval(self):
        identity.check_review(self.env, [self.review])
        for review in (dict(state="rejected"), dict(user=dict(login="MAKER", type="User")),
                       dict(user=dict(login="bot", type="Bot")), dict(environments=[dict(name="prod-release")])):
            with self.subTest(review=review), self.assertRaises(ValueError):
                identity.check_review(self.env, [self.review | review])
        with self.assertRaises(ValueError):
            identity.check_review(dict(self.env, STAGE="dev", ROLE="infra"), [])
        with self.assertRaises(ValueError):
            identity.check_review(dict(self.env, GITHUB_RUN_ATTEMPT="2"), [self.review])


class PlanTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.env = dict(STAGE="dev", GITHUB_SHA="abc", GITHUB_RUN_ATTEMPT="1", GITHUB_RUN_ID="100",
                        GITHUB_REPOSITORY_ID="22", TENANT="tenant", SUBSCRIPTION="sub",
                        GITHUB_REF="refs/heads/master", ALLOW_APPLY="true",
                        GITHUB_OUTPUT=str(Path(folder.name) / "output"),
                        GITHUB_STEP_SUMMARY=str(Path(folder.name) / "summary"))
        self.changes = [dict(resourceId="/resource", changeType="Modify", after={"value": "private"})]
        self.files = {"build": b"template", "build-params": b"parameters"}
        self.deployments = []

        def fake_output(cmd, **kwargs):
            if cmd == ["git", "rev-parse", "HEAD"]:
                return self.env["GITHUB_SHA"]
            self.assertEqual(["az", "deployment", "group", "what-if"], cmd[:4])
            return json.dumps(dict(status="Succeeded", changes=self.changes))

        def fake_run(cmd, **kwargs):
            if cmd[0] == "bicep":
                Path(cmd[-1]).write_bytes(self.files[cmd[1]])
            else:
                self.assertEqual(["az", "deployment", "group", "create"], cmd[:4])
                self.deployments.append(cmd)

        for method, fake in (("check_output", fake_output), ("run", fake_run)):
            mock = patch.object(plan.subprocess, method, side_effect=fake)
            mock.start()
            self.addCleanup(mock.stop)
        plan.run("preview", self.env)
        self.env["EXPECTED_DIGEST"] = Path(self.env["GITHUB_OUTPUT"]).read_text().strip().split("=")[1]

    def test_preview_redacts_values_and_never_deploys(self):
        self.assertNotIn("private", Path(self.env["GITHUB_STEP_SUMMARY"]).read_text())
        self.assertEqual([], self.deployments)

    def test_same_reviewed_plan_only(self):
        plan.run("apply", self.env)
        self.assertEqual(1, len(self.deployments))

    def test_reject_change_to_target_commit_run_or_approval(self):
        for name in ("TENANT", "SUBSCRIPTION", "GITHUB_SHA", "STAGE", "GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT",
                     "ALLOW_APPLY", "EXPECTED_DIGEST", "GITHUB_REF"):
            with self.subTest(name=name), patch.dict(self.env, {name: "prod" if name == "STAGE" else "changed"}):
                with self.assertRaises(ValueError):
                    plan.run("apply", self.env)
        self.assertEqual([], self.deployments)

    def test_reject_input_or_resource_drift(self):
        for name in self.files:
            with patch.dict(self.files, {name: b"changed"}), self.assertRaises(ValueError):
                plan.run("apply", self.env)
        self.changes[0]["after"]["value"] = "changed"
        with self.assertRaises(ValueError):
            plan.run("apply", self.env)
        self.assertEqual([], self.deployments)


if __name__ == "__main__":
    unittest.main()
