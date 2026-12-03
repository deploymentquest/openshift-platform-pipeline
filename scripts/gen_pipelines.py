#!/usr/bin/env python3
"""Generate platform-pipelines/pipelines/*.yaml.

Shared Tasks live in the platform-ci namespace, so every taskRef uses the Tekton
cluster resolver. Writing that by hand is repetitive, so the three pipelines are
generated here. Edit this file, run `python3 scripts/gen_pipelines.py`, commit both.
"""
from pathlib import Path
import yaml

OUT = Path(__file__).resolve().parent.parent / "platform-pipelines" / "pipelines"
NS = "platform-ci"
CI_IMAGE = "$(params.ci-image)"


def ref(name, ns=NS):
    return {"resolver": "cluster", "params": [
        {"name": "kind", "value": "task"}, {"name": "name", "value": name}, {"name": "namespace", "value": ns}]}


def task(name, task_name, params=None, after=None, ws=None, when_push=False, ns=NS, ci=True):
    t = {"name": name, "taskRef": ref(task_name, ns)}
    p = dict(params or {})
    if ci:
        p = {"CI_IMAGE": CI_IMAGE, **p}
    if p:
        t["params"] = [{"name": k, "value": v} for k, v in p.items()]
    if after:
        t["runAfter"] = after
    t["workspaces"] = [{"name": k, "workspace": v} for k, v in (ws or {"source": "source"}).items()]
    if when_push:
        t["when"] = [{"input": "$(params.event-type)", "operator": "in", "values": ["push", "incoming"]}]
    return t


def clone():
    return {
        "name": "clone",
        "taskRef": ref("git-clone", "openshift-pipelines"),
        "params": [{"name": "URL", "value": "$(params.repo-url)"},
                   {"name": "REVISION", "value": "$(params.revision)"}],
        "workspaces": [{"name": "output", "workspace": "source"},
                       {"name": "basic-auth", "workspace": "git-auth"}],
    }


def common_params(extra):
    base = [
        {"name": "repo-url", "type": "string"},
        {"name": "revision", "type": "string"},
        {"name": "event-type", "type": "string", "description": "pull_request | push (from Pipelines as Code)"},
        {"name": "ci-image", "type": "string", "default": "quay.example.com/YOUR_ORG/ci-tools:1.0"},
    ]
    return base + extra


def pipeline(name, desc, params, workspaces, tasks, finally_=None):
    spec = {"description": desc, "params": params,
            "workspaces": [{"name": w, **({"optional": True} if w == "dockerconfig" else {})} for w in workspaces],
            "tasks": tasks}
    if finally_:
        spec["finally"] = finally_
    return {"apiVersion": "tekton.dev/v1", "kind": "Pipeline",
            "metadata": {"name": name, "namespace": NS}, "spec": spec}


# ---------------------------------------------------------------- app-ci
CHECKS_APP = ["validate-python", "validate-yaml", "conftest-policy", "test-python", "source-security"]
app = pipeline(
    "app-ci",
    "GitHub PR/push -> Validation | Tests | Source Security -> Quality Gate -> "
    "[push only] OpenShift Builds (S2I default / Buildah) -> Quay -> Clair scan + SBOM + Chains signature "
    "-> release artifact digest written to the GitOps repo -> Argo CD deploys.",
    common_params([
        {"name": "image", "type": "string", "description": "quay.example.com/org/app (no tag)"},
        {"name": "build-strategy", "type": "string", "default": "source-to-image"},
        {"name": "builder-image", "type": "string", "default": "registry.access.redhat.com/ubi9/python-311:latest"},
        {"name": "gitops-repo", "type": "string", "description": "YOUR_ORG/gitops"},
        {"name": "gitops-values-file", "type": "string", "description": "apps/<app>/envs/dev/values.yaml"},
        {"name": "auto-merge", "type": "string", "default": "true", "description": "dev=true, prod=false (PR)"},
        {"name": "manifest-dirs", "type": "string", "default": "deploy"},
    ]),
    ["source", "git-auth", "dockerconfig"],
    [
        clone(),
        # --- Validation
        task("pylint", "validate-python", after=["clone"]),
        task("yaml-and-schemas", "validate-yaml", {"MANIFEST_DIRS": "$(params.manifest-dirs)"}, after=["clone"]),
        task("conftest", "conftest-policy", {"PATHS": "$(params.manifest-dirs)"}, after=["clone"]),
        # --- Tests
        task("unit-api-integration", "test-python", after=["clone"]),
        # --- Source security
        task("source-security", "source-security", after=["clone"]),
        # --- Gate
        task("quality-gate", "quality-gate",
             after=["pylint", "yaml-and-schemas", "conftest", "unit-api-integration", "source-security"]),
        # --- Application / container lane (push to main only)
        task("build-image", "build-image", {
            "GIT_URL": "$(params.repo-url)", "GIT_REVISION": "$(params.revision)",
            "IMAGE": "$(params.image)", "TAG": "$(params.revision)",
            "STRATEGY": "$(params.build-strategy)", "BUILDER_IMAGE": "$(params.builder-image)",
        }, after=["quality-gate"], ws={}, when_push=True, ci=False),
        task("sbom-attest", "sbom-attest", {
            "IMAGE_URL": "$(tasks.build-image.results.IMAGE_URL)",
            "IMAGE_DIGEST": "$(tasks.build-image.results.IMAGE_DIGEST)",
        }, after=["build-image"], ws={"source": "source", "dockerconfig": "dockerconfig"}, when_push=True),
        task("clair-scan", "quay-scan-check", {
            "IMAGE_URL": "$(tasks.build-image.results.IMAGE_URL)",
            "IMAGE_DIGEST": "$(tasks.build-image.results.IMAGE_DIGEST)",
        }, after=["build-image"], when_push=True),
        # --- GitOps desired state
        task("update-gitops", "gitops-update", {
            "GITOPS_REPO": "$(params.gitops-repo)", "FILE": "$(params.gitops-values-file)",
            "IMAGE_URL": "$(tasks.build-image.results.IMAGE_URL)",
            "IMAGE_DIGEST": "$(tasks.build-image.results.IMAGE_DIGEST)",
            "SOURCE_REVISION": "$(params.revision)", "AUTO_MERGE": "$(params.auto-merge)",
        }, after=["sbom-attest", "clair-scan"], ws={}, when_push=True),
    ],
)
for t in app["spec"]["tasks"]:
    if t["name"] in ("build-image", "update-gitops"):
        t.pop("workspaces", None)

# ---------------------------------------------------------------- infra-ci
infra = pipeline(
    "infra-ci",
    "Terraform + Ansible repo. PR: Validation | Tests | Source Security -> Quality Gate -> terraform plan "
    "+ policy (comment on PR). Push to main: plan + policy -> manual approval -> apply -> AAP configuration.",
    common_params([
        {"name": "environment", "type": "string", "default": "dev"},
        {"name": "pull-request-number", "type": "string", "default": ""},
        {"name": "repo-full-name", "type": "string", "default": ""},
        {"name": "approvers", "type": "array", "default": ["group:platform-approvers"]},
        {"name": "aap-url", "type": "string", "default": "https://aap.example.com"},
        {"name": "aap-job-template-id", "type": "string", "default": "0"},
    ]),
    ["source", "git-auth"],
    [
        clone(),
        # Validation
        task("terraform-validate", "validate-terraform", after=["clone"]),
        task("ansible-validate", "validate-ansible", after=["clone"]),
        task("yaml-and-schemas", "validate-yaml", after=["clone"]),
        # Tests
        task("terraform-test", "test-terraform", after=["clone"]),
        task("ansible-test", "test-ansible", after=["clone"]),
        # Source security
        task("source-security", "source-security", after=["clone"]),
        # Gate
        task("quality-gate", "quality-gate", after=[
            "terraform-validate", "ansible-validate", "yaml-and-schemas", "terraform-test", "ansible-test",
            "source-security"]),
        # Infrastructure lane: plan / policy
        task("plan-and-policy", "terraform-plan", {
            "ENVIRONMENT": "$(params.environment)", "PR_NUMBER": "$(params.pull-request-number)",
            "REPO": "$(params.repo-full-name)"}, after=["quality-gate"]),
        # Approval (push only, and only when the plan has changes)
        {
            "name": "approval",
            "taskRef": {"apiVersion": "openshift-pipelines.org/v1alpha1", "kind": "ApprovalTask"},
            "params": [
                {"name": "approvers", "value": ["$(params.approvers[*])"]},
                {"name": "numberOfApprovalsRequired", "value": "1"},
                {"name": "description", "value": "Apply Terraform plan to $(params.environment)? Review the plan in the PipelineRun logs / PR comment."},
            ],
            "runAfter": ["plan-and-policy"],
            "timeout": "24h",
            "when": [
                {"input": "$(params.event-type)", "operator": "in", "values": ["push", "incoming"]},
                {"input": "$(tasks.plan-and-policy.results.HAS_CHANGES)", "operator": "in", "values": ["true"]},
            ],
        },
        task("apply", "terraform-apply", {"ENVIRONMENT": "$(params.environment)"},
             after=["approval"], when_push=True),
        # AWS resource complete / VM provisioned -> AAP configuration
        task("aap-configuration", "aap-launch", {
            "AAP_URL": "$(params.aap-url)", "JOB_TEMPLATE_ID": "$(params.aap-job-template-id)",
            "LIMIT": "$(tasks.apply.results.AAP_LIMIT)",
            "EXTRA_VARS": '{"environment": "$(params.environment)"}'}, after=["apply"], ws={}, when_push=True),
    ],
)
for t in infra["spec"]["tasks"]:
    if t["name"] == "aap-configuration":
        t.pop("workspaces", None)
    if t["name"] in ("apply", "aap-configuration"):
        # Only when there is something to apply (a skipped approval must never let an apply through)
        t["when"].append({"input": "$(tasks.plan-and-policy.results.HAS_CHANGES)", "operator": "in", "values": ["true"]})

# ---------------------------------------------------------------- vm-image
vm = pipeline(
    "vm-image",
    "VM / OS image lane. PR: validation + security + gate. Push: build golden image -> containerDisk in Quay "
    "(approved boot source) -> SBOM + Clair + Chains signature -> boot-source digest written to GitOps repo "
    "(VM desired state) -> Argo CD rolls VMs.",
    common_params([
        {"name": "base-image-url", "type": "string"},
        {"name": "image", "type": "string", "description": "quay.example.com/org/golden-rhel9"},
        {"name": "customize-script", "type": "string", "default": "images/rhel9/customize.sh"},
        {"name": "gitops-repo", "type": "string"},
        {"name": "gitops-file", "type": "string", "default": "vms/boot-sources.yaml"},
        {"name": "gitops-yq-path", "type": "string", "default": ".bootSources.rhel9"},
    ]),
    ["source", "git-auth", "dockerconfig"],
    [
        clone(),
        task("yaml-and-schemas", "validate-yaml", after=["clone"]),
        task("source-security", "source-security", after=["clone"]),
        task("quality-gate", "quality-gate", after=["yaml-and-schemas", "source-security"]),
        task("golden-image", "vm-image-build", {
            "BASE_IMAGE_URL": "$(params.base-image-url)", "CUSTOMIZE_SCRIPT": "$(params.customize-script)",
            "IMAGE": "$(params.image)", "TAG": "$(params.revision)"},
            after=["quality-gate"], ws={"source": "source", "dockerconfig": "dockerconfig"}, when_push=True, ci=False),
        task("sbom-attest", "sbom-attest", {
            "IMAGE_URL": "$(tasks.golden-image.results.IMAGE_URL)",
            "IMAGE_DIGEST": "$(tasks.golden-image.results.IMAGE_DIGEST)"},
            after=["golden-image"], ws={"source": "source", "dockerconfig": "dockerconfig"}, when_push=True),
        task("clair-scan", "quay-scan-check", {
            "IMAGE_URL": "$(tasks.golden-image.results.IMAGE_URL)",
            "IMAGE_DIGEST": "$(tasks.golden-image.results.IMAGE_DIGEST)"},
            after=["golden-image"], when_push=True),
        task("update-vm-desired-state", "gitops-update", {
            "GITOPS_REPO": "$(params.gitops-repo)", "FILE": "$(params.gitops-file)",
            "YQ_PATH": "$(params.gitops-yq-path)",
            "IMAGE_URL": "$(tasks.golden-image.results.IMAGE_URL)",
            "IMAGE_DIGEST": "$(tasks.golden-image.results.IMAGE_DIGEST)",
            "SOURCE_REVISION": "$(params.revision)", "AUTO_MERGE": "false"},
            after=["sbom-attest", "clair-scan"], when_push=True),
    ],
)
for t in vm["spec"]["tasks"]:
    if t["name"] == "update-vm-desired-state":
        t.pop("workspaces", None)

OUT.mkdir(parents=True, exist_ok=True)


class Dumper(yaml.SafeDumper):
    def increase_indent(self, flow=False, indentless=False):
        return super().increase_indent(flow, False)


for name, doc in [("app-ci", app), ("infra-ci", infra), ("vm-image", vm)]:
    header = f"# GENERATED by scripts/gen_pipelines.py, edit there and re-run.\n"
    (OUT / f"{name}.yaml").write_text(header + yaml.dump(doc, Dumper=Dumper, sort_keys=False, width=140))
    print("wrote", OUT / f"{name}.yaml")
