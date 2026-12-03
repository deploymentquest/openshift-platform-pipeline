# Kubernetes / OpenShift manifest policy (conftest --namespace kubernetes)
package kubernetes

import rego.v1

workload_kinds := {"Deployment", "StatefulSet", "DaemonSet"}

containers contains c if {
	input.kind in workload_kinds
	some c in input.spec.template.spec.containers
}

deny contains msg if {
	some c in containers
	not c.resources.limits.memory
	msg := sprintf("%s/%s: container %q must set resources.limits.memory", [input.kind, input.metadata.name, c.name])
}

deny contains msg if {
	some c in containers
	not contains(c.image, "@sha256:")
	endswith(c.image, ":latest")
	msg := sprintf("%s/%s: container %q uses :latest; deploy by digest", [input.kind, input.metadata.name, c.name])
}

deny contains msg if {
	some c in containers
	c.securityContext.privileged == true
	msg := sprintf("%s/%s: container %q must not be privileged", [input.kind, input.metadata.name, c.name])
}

deny contains msg if {
	input.kind == "Route"
	not input.spec.tls
	msg := sprintf("Route/%s must use TLS", [input.metadata.name])
}

deny contains msg if {
	input.kind == "VirtualMachine"
	not input.metadata.labels.owner
	msg := sprintf("VirtualMachine/%s must have an 'owner' label", [input.metadata.name])
}

warn contains msg if {
	some c in containers
	not c.readinessProbe
	msg := sprintf("%s/%s: container %q has no readinessProbe", [input.kind, input.metadata.name, c.name])
}
