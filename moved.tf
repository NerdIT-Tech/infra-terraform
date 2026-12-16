# State moves from the one-module-block-per-repository layout to the
# repository list (repositories.tf, ADR-0005). Each block moves every object
# in that module instance, including gitops's CI role pair. Delete this file
# once the apply that carries it has landed and a later plan is clean.

moved {
  from = module.infra_terraform
  to   = module.repository["infra-terraform"]
}

moved {
  from = module.servicenow_sdk_for_go
  to   = module.repository["servicenow-sdk-for-go"]
}

moved {
  from = module.dot_github
  to   = module.repository[".github"]
}

moved {
  from = module.tplink_omada_sdk_for_go
  to   = module.repository["tplink-omada-sdk-for-go"]
}

moved {
  from = module.terraform_provider_omada
  to   = module.repository["terraform-provider-omada"]
}

moved {
  from = module.pkg_linux
  to   = module.repository["pkg-linux"]
}

moved {
  from = module.secret_lifecycle_orchestrator
  to   = module.repository["secret-lifecycle-orchestrator"]
}

moved {
  from = module.infra_runners
  to   = module.repository["infra-runners"]
}

moved {
  from = module.devcontainer_features
  to   = module.repository["devcontainer-features"]
}

moved {
  from = module.software_factory
  to   = module.repository["software-factory"]
}

moved {
  from = module.gitops
  to   = module.repository["gitops"]
}

moved {
  from = module.homeassistant_iac
  to   = module.repository["homeassistant-iac"]
}

moved {
  from = module.ai_tools
  to   = module.repository["ai-tools"]
}

moved {
  from = module.adr
  to   = module.repository["adr"]
}
