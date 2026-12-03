# gitops: desired state

Argo CD (OpenShift GitOps) is the **deployment authority**. It syncs OpenShift to match this repo.
Pipelines never deploy directly. They open commits or PRs here.

| Path | What it is |
|---|---|
| `argocd/apps/` | Argo CD `Application`s (app-of-apps, managed by `root`) |
| `platform/` | Namespaces and platform config |
| `apps/sample-app/` | Helm chart + per-environment values (the image digest is written by `app-ci`) |
| `apps/sample-function/` | Serverless (Knative) example |
| `vms/` | VirtualMachines (Helm), `boot-sources.yaml` (golden image digests written by `vm-image`), AAP PostSync hook |

**Roll back** = `git revert` the commit. **Drift** = Argo CD self-heal reverts manual changes.
