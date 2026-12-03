# Setup guide

Do these in order. Steps marked **(admin)** need cluster-admin.

## 0. Prerequisites
- OpenShift 4.16+ cluster, `oc` and `tkn` CLIs, cluster-admin for bootstrap
- GitHub org where you can create repos and a GitHub App
- Quay (quay.io or Red Hat Quay) organization with Clair scanning enabled
- Ansible Automation Platform 2.4/2.5 with a job template that runs `playbooks/site.yml` then `playbooks/compliance.yml`
- AWS account + S3 bucket for Terraform state

## 1. Customize placeholders
```bash
./scripts/customize.sh --org <github-org> --quay <quay-host> --aap <https://aap-host>
grep -rn "REPLACE_ME\|example.com" .   # review what's left (VPC IDs, AMI, mirror URL, AAP template IDs)
```

## 2. Create the GitHub repos
Copy each folder in `repo-templates/` into its own repo (`sample-app`, `platform-infra`, `vm-images`, `gitops`), and push **this** repo as `openshift-platform-pipeline`.
Protect `main` on every repo: require PR review and the Pipelines as Code check.

## 3. Install operators (admin)
```bash
oc apply -f bootstrap/operators/
# installPlanApproval is Manual: approve each InstallPlan
oc get installplan -A
oc patch installplan <name> -n <ns> --type merge -p '{"spec":{"approved":true}}'
```
The `HyperConverged` and `KnativeServing` resources apply once their CRDs exist. Re-run `oc apply` if they failed the first time.
Check channels against your OpenShift version: `oc get packagemanifest <name> -o jsonpath='{.status.channels[*].name}'`.

## 4. Tekton config (admin)
```bash
oc patch tektonconfig config --type=merge -p "$(yq -o=json 'select(.kind=="TektonConfig") | {"spec": .spec}' bootstrap/tekton/tektonconfig-chains.yaml)"
cosign generate-key-pair k8s://openshift-pipelines/signing-secrets
oc apply -f bootstrap/tekton/manual-approval-gate.yaml
oc apply -f bootstrap/tekton/namespaces-rbac.yaml
```

## 5. Secrets (per CI namespace, e.g. `team-a-ci`). Never commit these.
| Secret | Keys | Used by |
|---|---|---|
| `quay-push` (dockerconfigjson) | `.dockerconfigjson` | Shipwright push, buildah, syft/cosign. Also `oc secrets link pipeline quay-push` |
| `quay-api-token` | `token` | Clair scan check (Quay OAuth token with repo:read) |
| `gitops-github-token` | `token` | Commits/PRs to the GitOps repo, PR comments (fine-grained token, contents + pull requests) |
| `aws-terraform` | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | Terraform. **Prefer short-lived STS credentials / IRSA in production** |
| `aap-token` | `token` | AAP launch (also create in each VM namespace for the PostSync hook) |
| `aap-ssh-pubkey` (VM namespaces) | `key` | AAP's SSH public key injected into Linux VMs |

```bash
oc create secret docker-registry quay-push -n team-a-ci --docker-server=quay.example.com --docker-username=... --docker-password=...
oc secrets link pipeline quay-push -n team-a-ci
oc create secret generic gitops-github-token -n team-a-ci --from-literal=token=...
```
The `sbom-attest` task reads the Chains key `k8s://openshift-pipelines/signing-secrets`. Either grant the CI `pipeline` ServiceAccount `get` on that one secret, or create a separate attestation key in the CI namespace and change `SIGNING_KEY`.

## 6. Pipelines as Code (admin)
```bash
tkn pac bootstrap github        # creates the GitHub App + webhook
oc apply -f bootstrap/pac/repositories.yaml
```
Install the GitHub App on the four repos.

## 7. Build the ci-tools image
```bash
podman build -f images/ci-tools/Containerfile -t quay.example.com/YOUR_ORG/ci-tools:1.0 .
podman push quay.example.com/YOUR_ORG/ci-tools:1.0
```
(Later, build it through `app-ci` with `build-strategy: buildah`.)

## 8. Start GitOps (admin)
```bash
oc apply -f bootstrap/gitops/root-app.yaml
```
Argo CD now creates `platform` (namespaces), `platform-pipelines` (shared Tasks/Pipelines in `platform-ci`), the sample apps and the VMs.
Argo CD needs permission for KubeVirt and Knative resources in the managed namespaces. The `argocd.argoproj.io/managed-by` label covers namespaced resources.

## 9. First run
1. Open a PR on `sample-app`. You'll see the PaC check: validation, tests, security, gate.
2. Merge it. The pipeline builds with S2I, pushes, scans, attests, signs, and commits the digest to `gitops/apps/sample-app/envs/dev/values.yaml`. Argo CD deploys.
3. Verify the signature: `cosign verify --key k8s://openshift-pipelines/signing-secrets quay.example.com/YOUR_ORG/sample-app@<digest>`
4. Open a PR on `platform-infra`. The plan is posted as a PR comment. Merge it, approve with `tkn approvaltask approve` (or in the console), and the apply runs, then AAP.

## Known decisions to make
- **Molecule in-cluster** needs nested containers. Either bind the CI SA to a custom SCC (e.g. based on `nonroot-v2` plus `SETUID`/`SETGID` and `/dev/fuse`), or set `RUN_MOLECULE=false` and run Molecule on a dedicated runner.
- **Prod promotion**: dev auto-merges. Prod is a PR copying the dev digest (add a small promotion pipeline later).
- **Enforce signatures at deploy time** (recommended next step): use Red Hat Advanced Cluster Security or a Sigstore policy controller so OpenShift only runs images signed by Chains.
- **Existing VMs and new golden images**: changing a boot-source digest affects new VMs. Rebuild VMs to adopt a new image, or patch in place with AAP.
- **Windows golden images**: see `repo-templates/vm-image-repo/images/windows/README.md`.
