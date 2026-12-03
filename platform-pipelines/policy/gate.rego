# QUALITY / POLICY GATE
# Input: {"reports": [ <every .reports/*.summary.json> ]}
# Tune thresholds here. Every change is reviewed by PR, so the gate itself is GitOps-managed.
package gate

import rego.v1

reports_of(cat) := [r | some r in input.reports; r.category == cat]

count_of(cat, sev) := sum([object.get(r.findings, sev, 0) | some r in reports_of(cat)])

deny contains msg if {
	n := count_of("secrets", "critical")
	n > 0
	msg := sprintf("Secret scan: %d secret(s) found", [n])
}

deny contains msg if {
	n := count_of("sast", "critical")
	n > 0
	msg := sprintf("SAST: %d high-severity finding(s)", [n])
}

deny contains msg if {
	n := count_of("dependencies", "critical")
	n > 0
	msg := sprintf("Dependency scan: %d CRITICAL CVE(s)", [n])
}

deny contains msg if {
	n := count_of("iac", "high")
	n > 0
	msg := sprintf("IaC security: %d HIGH/CRITICAL misconfiguration(s)", [n])
}

deny contains msg if {
	some r in reports_of("license")
	count(r.forbidden) > 0
	msg := sprintf("License policy: forbidden license(s) %v", [r.forbidden])
}

warn contains msg if {
	n := count_of("dependencies", "high")
	n > 0
	msg := sprintf("Dependency scan: %d HIGH CVE(s), fix soon", [n])
}
