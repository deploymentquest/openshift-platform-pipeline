# Diagram → code map

Every stage of the pipeline, and where it's implemented.

| Diagram box | Implementation |
|---|---|
| **GitHub source of truth**: app source, Terraform, Ansible, VM definitions/images, K8s manifests, platform GitOps, pipeline definitions | `repo-templates/app-repo`, `infra-repo/terraform`, `infra-repo/ansible`, `vm-image-repo`, `gitops-repo`, and this repo (`platform-pipelines/`) |
| **PR / Push event** → **Pipelines as Code** | `.tekton/pull-request.yaml` + `.tekton/push.yaml` in each repo; `bootstrap/pac/repositories.yaml` |
| **OpenShift Pipelines / Tekton** | `platform-pipelines/pipelines/{app-ci,infra-ci,vm-image}.yaml`, resolved with the cluster resolver from `platform-ci` |
| **Validation**: pylint, yamllint, JSON/YAML schemas, terraform fmt, terraform validate, tflint, conftest, ansible-lint, ansible syntax | `tasks/validate-python`, `validate-yaml` (yamllint, kubeconform, check-jsonschema), `validate-terraform`, `conftest-policy`, `validate-ansible` |
| **Tests**: unit, API, integration, pytest, Terraform Test, Molecule, ansible-test | `tasks/test-python`, `test-terraform` (`terraform/tests/*.tftest.hcl`), `test-ansible` (Molecule + ansible-test) |
| **Source security**: SAST, dependency scan, secret scan, IaC security, policy checks, license policy | `tasks/source-security` (semgrep, trivy fs, gitleaks, checkov, trivy license) → reports |
| **Quality / Policy Gate** | `tasks/quality-gate` + `policy/gate.rego` |
| **App / Container lane**: OpenShift Builds / Shipwright, S2I (default), Buildah | `tasks/build-image` (BuildRun with `source-to-image` or `buildah` ClusterBuildStrategy) |
| **Quay** → **Scan (Clair)**, **SBOM**, **Signature / Attestation (Tekton Chains)** | `tasks/quay-scan-check`, `tasks/sbom-attest`, `bootstrap/tekton/tektonconfig-chains.yaml` (Chains signs via `IMAGE_URL`/`IMAGE_DIGEST` results) |
| **Release artifact** | The signed digest emitted by `build-image` |
| **VM / OS image lane**: VM Image Pipeline (Linux/Windows) → Golden VM image → Quay / approved boot source | `pipelines/vm-image`, `tasks/vm-image-build`, `vm-image-repo/images/rhel9/customize.sh`, `images/windows/README.md` |
| **VM desired state** | `gitops-repo/vms/boot-sources.yaml` + `vms/envs/dev.yaml` |
| **GitHub GitOps (desired state)** | `tasks/gitops-update` writes digests to `gitops-repo` (auto-merge for dev, PR for prod) |
| **Argo CD / Helm (deployment authority)** | `bootstrap/gitops/root-app.yaml`, `gitops-repo/argocd/apps/*`, Helm charts in `apps/sample-app/chart` and `vms/chart` |
| **OpenShift: Containers, Serverless, VirtualMachines (Linux/Windows)** | `apps/sample-app` (Deployment), `apps/sample-function` (Knative Service), `vms/chart/templates/virtualmachines.yaml` |
| **VM ready** → **Ansible Automation Platform** | `vms/chart/templates/aap-postsync-hook.yaml` (waits for Ready + AgentConnected, launches the AAP job template) |
| **Guest OS configuration: Linux (SSH) / Windows (WinRM)** | `infra-repo/ansible/roles/linux_baseline`, `roles/windows_baseline`, `inventory/group_vars/*`, `inventory/openshift-vms.kubevirt.yml` |
| **Configuration / compliance checks** | `infra-repo/ansible/playbooks/compliance.yml` |
| **Infrastructure lane**: Terraform → plan / policy / approval | `tasks/terraform-plan` (plan + `policy/terraform.rego` + PR comment), `ApprovalTask` in `infra-ci`, `tasks/terraform-apply` |
| **AWS-native resources** / **External VM infrastructure** | `infra-repo/terraform/main.tf` (S3 bucket; EC2 VMs + security group) |
| **AWS resource complete / VM provisioned** → **AAP configuration** | `terraform-apply` emits `aap_hosts` → `tasks/aap-launch` |
