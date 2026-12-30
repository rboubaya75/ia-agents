module "agentcore_container_repository" {
  source = "../../modules/ecr_container_repository"

  name         = "${local.name_prefix}-agentcore-runtime"
  force_delete = true
  tags         = local.common_tags

  # Un agent inchange garde longtemps la meme image : une expiration par comptage
  # supprimerait celle qu'il utilise.
  expire_tagged_images = false
}
