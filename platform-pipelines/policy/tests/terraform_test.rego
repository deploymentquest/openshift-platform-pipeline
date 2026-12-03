package terraform

import rego.v1

good_instance := {"address": "aws_instance.vm", "type": "aws_instance", "change": {"actions": ["create"], "after": {
	"tags_all": {"Owner": "team-a", "CostCenter": "123", "ManagedBy": "terraform"},
	"metadata_options": [{"http_tokens": "required"}],
}}}

test_good_instance_passes if {
	count(deny) == 0 with input as {"resource_changes": [good_instance]}
}

test_missing_tags_denied if {
	bad := json.patch(good_instance, [{"op": "replace", "path": "/change/after/tags_all", "value": {"Owner": "x"}}])
	count(deny) == 1 with input as {"resource_changes": [bad]}
}

test_imdsv1_denied if {
	bad := json.patch(good_instance, [{"op": "replace", "path": "/change/after/metadata_options", "value": [{"http_tokens": "optional"}]}])
	count(deny) == 1 with input as {"resource_changes": [bad]}
}

test_ssh_open_denied if {
	sg := {"address": "aws_security_group.web", "type": "aws_security_group", "change": {"actions": ["create"], "after": {
		"tags_all": {"Owner": "a", "CostCenter": "b", "ManagedBy": "c"},
		"ingress": [{"from_port": 22, "to_port": 22, "cidr_blocks": ["0.0.0.0/0"]}],
	}}}
	count(deny) == 1 with input as {"resource_changes": [sg]}
}

test_protected_delete_denied if {
	db := {"address": "aws_db_instance.main", "type": "aws_db_instance", "change": {"actions": ["delete"], "after": null}}
	count(deny) == 1 with input as {"resource_changes": [db]}
}
