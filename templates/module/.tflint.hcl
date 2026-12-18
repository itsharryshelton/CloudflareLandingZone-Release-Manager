# TFLint configuration for a Cloudflare Landing Zone module.
#
# ci.yml points TFLINT_CONFIG_FILE at this file with an absolute path, so
# `tflint --recursive` keeps using it as it descends into examples/ and any
# local child module rather than falling back to defaults per directory.

config {
  # `local`: the lint job runs no `terraform init`, so only child modules on
  # disk, such as modules/schema, are descended into.
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# Variable descriptions are the module's documentation, read from an editor's
# hover tooltip and from the Registry's Inputs tab.
rule "terraform_documented_variables" {
  enabled = true
}

rule "terraform_documented_outputs" {
  enabled = true
}

rule "terraform_typed_variables" {
  enabled = true
}

rule "terraform_naming_convention" {
  enabled = true
}

rule "terraform_required_version" {
  enabled = true
}

rule "terraform_required_providers" {
  enabled = true
}
