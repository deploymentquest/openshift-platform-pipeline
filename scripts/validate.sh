#!/usr/bin/env bash
# Every check that can run without a cluster. Needs: yamllint, conftest, python3+pyyaml,
# optional: terraform, helm, ansible-lint, pytest (skipped with a note if missing).
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
step() { echo; echo "=== $*"; }
have() { command -v "$1" >/dev/null 2>&1; }
run() { if "$@"; then echo "PASS"; else echo "FAIL"; fail=1; fi; }

step "yamllint (platform)";          run yamllint -s .
for r in app-repo infra-repo vm-image-repo gitops-repo; do
  step "yamllint ($r)";              (cd repo-templates/$r && run yamllint -s .)
done
step "pipeline consistency";         run python3 scripts/check_pipelines.py
step "policy unit tests";            run conftest verify --policy platform-pipelines/policy

if have helm; then
  step "helm render + kubernetes policy (sample-app)"
  run bash -c 'helm template sample-app repo-templates/gitops-repo/apps/sample-app/chart \
      -f repo-templates/gitops-repo/apps/sample-app/envs/dev/values.yaml > /tmp/sample-app.yaml &&
      conftest test --policy platform-pipelines/policy --namespace kubernetes /tmp/sample-app.yaml'
  step "helm render + kubernetes policy (vms)"
  run bash -c 'helm template vms repo-templates/gitops-repo/vms/chart \
      -f repo-templates/gitops-repo/vms/boot-sources.yaml -f repo-templates/gitops-repo/vms/envs/dev.yaml > /tmp/vms.yaml &&
      conftest test --policy platform-pipelines/policy --namespace kubernetes /tmp/vms.yaml'
else echo; echo "(helm not installed: skipping chart render)"; fi

TF=""; have terraform && TF=terraform; [ -z "$TF" ] && have tofu && TF=tofu   # OpenTofu works too
if [ -n "$TF" ]; then
  T=repo-templates/infra-repo/terraform
  step "$TF fmt";      run $TF -chdir=$T fmt -check -recursive
  step "$TF validate"; run bash -c "$TF -chdir=$T init -backend=false -input=false >/dev/null && $TF -chdir=$T validate"
  step "$TF test";     run $TF -chdir=$T test
else echo; echo "(terraform/tofu not installed: skipping)"; fi

if have ansible-lint; then
  step "ansible-lint"; (cd repo-templates/infra-repo/ansible && run ansible-lint)
else echo; echo "(ansible-lint not installed: skipping)"; fi

if have pytest; then
  step "app tests"; (cd repo-templates/app-repo && run python3 -m pytest -q)
fi

echo; [ $fail -eq 0 ] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED"
exit $fail
