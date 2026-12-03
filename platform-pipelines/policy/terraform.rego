# Terraform plan policy. Input: `terraform show -json tfplan`
package terraform

import rego.v1

changes := [rc | some rc in input.resource_changes; not "no-op" in rc.change.actions]

creating_or_updating := [rc | some rc in changes; some a in rc.change.actions; a in {"create", "update"}]

required_tags := {"Owner", "CostCenter", "ManagedBy"}

taggable := {"aws_instance", "aws_s3_bucket", "aws_vpc", "aws_db_instance", "aws_security_group"}

protected := {"aws_db_instance", "aws_s3_bucket", "aws_kms_key"}

deny contains msg if {
	some rc in creating_or_updating
	rc.type in taggable
	tags := object.get(rc.change.after, "tags_all", object.get(rc.change.after, "tags", {}))
	missing := required_tags - {k | some k, _ in tags}
	count(missing) > 0
	msg := sprintf("%s is missing required tags: %v", [rc.address, missing])
}

deny contains msg if {
	some rc in changes
	rc.type in protected
	"delete" in rc.change.actions
	msg := sprintf("%s would be DESTROYED (protected type). Requires a break-glass change.", [rc.address])
}

deny contains msg if {
	some rc in creating_or_updating
	rc.type == "aws_security_group"
	some rule in object.get(rc.change.after, "ingress", [])
	"0.0.0.0/0" in object.get(rule, "cidr_blocks", [])
	rule.from_port <= 22
	rule.to_port >= 22
	msg := sprintf("%s opens SSH (22) to the internet", [rc.address])
}

deny contains msg if {
	some rc in creating_or_updating
	rc.type == "aws_security_group"
	some rule in object.get(rc.change.after, "ingress", [])
	"0.0.0.0/0" in object.get(rule, "cidr_blocks", [])
	rule.from_port <= 3389
	rule.to_port >= 3389
	msg := sprintf("%s opens RDP (3389) to the internet", [rc.address])
}

deny contains msg if {
	some rc in creating_or_updating
	rc.type == "aws_s3_bucket_public_access_block"
	some k in ["block_public_acls", "block_public_policy", "ignore_public_acls", "restrict_public_buckets"]
	rc.change.after[k] == false
	msg := sprintf("%s must keep %s = true", [rc.address, k])
}

deny contains msg if {
	some rc in creating_or_updating
	rc.type == "aws_instance"
	object.get(rc.change.after, "metadata_options", [{}])[0].http_tokens != "required"
	msg := sprintf("%s must enforce IMDSv2 (metadata_options.http_tokens = \"required\")", [rc.address])
}
