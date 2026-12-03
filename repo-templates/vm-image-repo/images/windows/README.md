# Windows golden image

Windows images are built differently from Linux because they need an installer ISO, VirtIO drivers and sysprep.

**Recommended approach:** use the KubeVirt Tekton `windows-efi-installer` pipeline that ships with OpenShift Virtualization (see "Creating Windows VMs using Tekton" in the OpenShift Virtualization docs). It:

1. Boots the Windows Server ISO with VirtIO drivers attached.
2. Runs an unattended install (`autounattend.xml`).
3. Enables WinRM over HTTPS (5986) for Ansible Automation Platform, then sysprep-generalizes.
4. Produces a DataVolume / boot source.

Then add a step that exports that disk as a containerDisk to Quay (`quay.example.com/YOUR_ORG/golden-windows2022`), and runs `gitops-update` with `YQ_PATH=.bootSources.windows2022`, the same as the Linux lane.

Put your `autounattend.xml` and post-install PowerShell in this folder. **Never commit the product key or the local admin password.** Inject them from a Secret at build time.
