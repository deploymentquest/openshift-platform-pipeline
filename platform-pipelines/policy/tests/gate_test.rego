package gate

import rego.v1

test_clean_passes if {
	count(deny) == 0 with input as {"reports": [
		{"category": "secrets", "findings": {"critical": 0}},
		{"category": "dependencies", "findings": {"critical": 0, "high": 2}},
		{"category": "license", "forbidden": []},
	]}
}

test_secret_blocks if {
	count(deny) == 1 with input as {"reports": [{"category": "secrets", "findings": {"critical": 1}}]}
}

test_critical_cve_blocks if {
	count(deny) == 1 with input as {"reports": [{"category": "dependencies", "findings": {"critical": 3}}]}
}

test_forbidden_license_blocks if {
	count(deny) == 1 with input as {"reports": [{"category": "license", "forbidden": ["AGPL-3.0"]}]}
}
