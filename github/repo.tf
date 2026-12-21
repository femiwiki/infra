locals {
  default_repo = {
    # branch_protection
    enforce_admins = false,
    # temporarily disable requiring reviews due to too few development members.
    required_pull_request_reviews = [],
  }
  with_cd = merge(local.default_repo, {
    enforce_admins = true,
  })
  docker = merge(local.default_repo, {
    enforce_admins = true,
  })
  bot = local.with_cd
}

module "infra" {
  source                        = "./modules/github-repository"
  name                          = "infra"
  description                   = ":evergreen_tree: Terraforming Femiwiki Infrastructure"
  enforce_admins                = false
  required_pull_request_reviews = local.with_cd.required_pull_request_reviews
  required_status_checks_contexts = [
    "lint gate",
    "tofu gate",
  ]
  default_status_checks = []
  topics = [
    "terraform",
  ]
}

module "femiwiki" {
  source                        = "./modules/github-repository"
  name                          = "femiwiki"
  description                   = ":earth_asia: 문서화된 페미위키 기술 정보 및 이슈 트래킹 정보 제공"
  homepage_url                  = "https://femiwiki.com"
  required_pull_request_reviews = local.default_repo.required_pull_request_reviews
  topics = [
    "feminism",
    "wiki",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "docker_mediawiki" {
  source                          = "./modules/github-repository"
  name                            = "docker-mediawiki"
  description                     = ":whale: Dockerized Femiwiki's mediawiki server"
  delete_branch_on_merge          = true
  enforce_admins                  = local.docker.enforce_admins
  required_pull_request_reviews   = local.docker.required_pull_request_reviews
  required_status_checks_contexts = ["required"]
  topics = [
    "docker-compose",
    "docker-image",
    "server",
    "wiki",
  ]
  default_status_checks = []
}

module "docker_poolcounter" {
  source                        = "./modules/github-repository"
  name                          = "docker-poolcounter"
  description                   = ":whale: Dockerized PoolCounter for MediaWiki"
  delete_branch_on_merge        = true
  enforce_admins                = local.docker.enforce_admins
  required_pull_request_reviews = local.docker.required_pull_request_reviews
  topics = [
    "docker-image",
    "mediawiki",
    "poolcounter",
  ]

  required_status_checks_contexts = [
    "hadolint",
    "rumdl",
    "actionlint",
  ]
  archived = true
}

module "rankingbot" {
  source                        = "./modules/github-repository"
  name                          = "rankingbot"
  description                   = ":robot: 랭킹봇"
  homepage_url                  = "https://femiwiki.com/w/%EC%82%AC%EC%9A%A9%EC%9E%90:%EB%9E%AD%ED%82%B9%EB%B4%87"
  enforce_admins                = local.bot.enforce_admins
  required_pull_request_reviews = local.bot.required_pull_request_reviews
  topics = [
    "bot",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "tweetbot" {
  source                        = "./modules/github-repository"
  name                          = "tweetbot"
  description                   = "🐦 페미위키 트위터 봇"
  homepage_url                  = "https://femiwiki.com/w/%EC%82%AC%EC%9A%A9%EC%9E%90:%ED%8A%B8%EC%9C%97%EB%B4%87"
  enforce_admins                = local.bot.enforce_admins
  required_pull_request_reviews = local.bot.required_pull_request_reviews
  topics = [
    "bot",
    "twitter",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "remote_gadgets" {
  source      = "./modules/github-repository"
  name        = "remote-gadgets"
  description = "📽️ External repository for JavaScript/CSS on Femiwiki"
  topics = [
    "bot",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "femiwiki_github_io" {
  source                          = "./modules/github-repository"
  name                            = "femiwiki.github.io"
  description                     = "Static pages published by the Femiwiki team"
  homepage_url                    = "https://femiwiki.github.io/"
  pages_build_type                = "workflow"
  required_status_checks_contexts = ["required"]
  topics = [
    "static-site",
    "wikven",
  ]
  default_status_checks = []
  kept_branches         = ["data"]
}

module "dot_github" {
  source                          = "./modules/github-repository"
  name                            = ".github"
  description                     = "Community health files"
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "legunto" {
  source      = "./modules/github-repository"
  name        = "legunto"
  description = "Fetch MediaWiki Scribunto modules from wikis"
  topics = [
    "scribunto",
  ]
  required_status_checks_contexts = ["required", "repository-only"]
  default_status_checks           = []
}

module "maintenance" {
  source                          = "./modules/github-repository"
  name                            = "maintenance"
  description                     = ":wrench: 페미위키 점검 페이지"
  homepage_url                    = "https://femiwiki.github.io/maintenance/"
  pages_build_type                = "workflow"
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
  topics = [
    "website",
  ]
}

module "caddy_mwcache" {
  source      = "./modules/github-repository"
  name        = "caddy-mwcache"
  description = ":wrench: Caddy anonymous cache plugin for MediaWiki"
  topics = [
    "caddy",
    "caddy2",
    "plugin",
    "caddy-plugin",
    "caddy-module",
    "cache",
    "mediawiki",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "caddy_cloudfront_ip" {
  source      = "./modules/github-repository"
  name        = "caddy-cloudfront-ip"
  description = "Caddy IP source module that trusts CloudFront's origin-facing ranges"
  topics = [
    "caddy",
    "caddy2",
    "caddy-plugin",
    "caddy-module",
    "cloudfront",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "ooui_femiwiki_theme" {
  source      = "./modules/github-repository"
  name        = "OOUIFemiwikiTheme"
  description = ":jack_o_lantern: OOUI Femiwiki Theme"
  topics = [
    "ooui-theme",
    "ooui",
    "theme",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "quibble_action" {
  source      = "./modules/github-repository"
  name        = "quibble-action"
  description = "⏯️ Quibble is for setting up a MediaWiki instance and running various tests against it."
  topics = [
    "quibble",
    "mediawiki",
    "github-actions",
  ]

  required_pull_request_reviews   = []
  required_status_checks_contexts = ["required", "semantic-pull-request", "repository-only"]
  default_status_checks           = []
}

module "terraform_github_tacos" {
  source      = "./modules/github-repository"
  name        = "terraform-github-tacos"
  description = "GitHub Actions and an OpenTofu module that plan in the PR and apply on environment approval"
  topics = [
    "github-actions",
    "opentofu",
    "tacos",
  ]

  required_pull_request_reviews   = []
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
  pages_build_type                = "workflow"
  homepage_url                    = "https://femiwiki.github.io/terraform-github-tacos/"
}

module "lambda" {
  source      = "./modules/github-repository"
  name        = "lambda"
  description = "A simple lambda function which subscribes AWS SNS to ping Femiwiki's Discord webhook."
  topics = [
    "lambda",
    "aws",
    "rust",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "terraform-provider-mediawiki" {
  source      = "./modules/github-repository"
  name        = "terraform-provider-mediawiki"
  description = "💜"
  topics = [
    "mediawiki",
    "terraform-provider",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

# main holds only the automation; the provider is on the patches branch, which
# is force-pushed when the automation rebases it onto each upstream release.
module "terraform_provider_docker" {
  source      = "./modules/github-repository"
  name        = "terraform-provider-docker-per-resource-host"
  description = "Fork of kreuzwerker/terraform-provider-docker with a per-resource Docker host"
  fork_source = {
    owner = "kreuzwerker"
    repo  = "terraform-provider-docker"
  }
  default_branch                  = "main"
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
  topics = [
    "docker",
    "terraform-provider",
  ]
}

module "fedifeeds" {
  source      = "./modules/github-repository"
  name        = "FediFeeds"
  description = "MediaWiki extension to follow wiki pages and categories from the Fediverse"
  topics = [
    "activitypub",
    "fediverse",
    "mediawiki",
    "mediawiki-extension",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
  pages_build_type                = "workflow"
  homepage_url                    = "https://femiwiki.github.io/FediFeeds/"
}

module "delayed_job_queue" {
  source      = "./modules/github-repository"
  name        = "DelayedJobQueue"
  description = "MediaWiki extension that adds delayed jobs to the database job queue"
  topics = [
    "mediawiki",
    "mediawiki-extension",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "least_privilege_groups" {
  source      = "./modules/github-repository"
  name        = "LeastPrivilegeGroups"
  description = "MediaWiki extension that splits sysop and bureaucrat into small user groups named after their jobs"
  topics = [
    "mediawiki",
    "mediawiki-extension",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "property_suggester_local_stats" {
  source      = "./modules/github-repository"
  name        = "PropertySuggesterLocalStats"
  description = "MediaWiki extension that fills PropertySuggester's statistics from the wiki's own Wikibase items"
  topics = [
    "mediawiki",
    "mediawiki-extension",
    "wikibase",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "activitypub_keys" {
  source      = "./modules/github-repository"
  name        = "activitypub-keys"
  description = "PHP library to fetch ActivityPub actors' public keys, confirm their owners and verify signed requests"
  topics = [
    "activitypub",
    "http-signatures",
    "php",
  ]
  required_status_checks_contexts = ["required", "semantic-pull-request"]
  default_status_checks           = []
}

module "http_signatures" {
  source      = "./modules/github-repository"
  name        = "http-signatures"
  description = "PHP library to sign and verify HTTP signatures as ActivityPub servers use them"
  topics = [
    "activitypub",
    "http-signatures",
    "php",
  ]
  required_status_checks_contexts = ["required", "semantic-pull-request"]
  default_status_checks           = []
}

module "webfinger" {
  source      = "./modules/github-repository"
  name        = "webfinger"
  description = "PHP library to parse WebFinger resources and build their answers"
  topics = [
    "activitypub",
    "php",
    "webfinger",
  ]
  required_status_checks_contexts = ["required", "semantic-pull-request"]
  default_status_checks           = []
}

module "terraform_aws_mediawiki_chart_renderer" {
  source      = "./modules/github-repository"
  name        = "terraform-aws-mediawiki-chart-renderer"
  description = "OpenTofu module for an AWS Lambda that renders charts for MediaWiki's Chart extension"
  topics = [
    "aws-lambda",
    "mediawiki",
    "opentofu",
    "terraform-module",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

module "status" {
  source           = "./modules/github-repository"
  name             = "status"
  description      = ":green_heart: 페미위키가 지금 이용 가능한지"
  homepage_url     = "https://status.femiwiki.com"
  pages_build_type = "legacy"
  pages_cname      = "status.femiwiki.com"
  topics = [
    "status",
  ]
  required_status_checks_contexts = ["required"]
  default_status_checks           = []
}

resource "github_repository_file" "status_index" {
  repository          = module.status.name
  branch              = "main"
  file                = "index.html"
  content             = file("${path.module}/res/status-index.html")
  commit_message      = "Send a reader to the board"
  overwrite_on_create = true
}

# An apply waits in its workspace's environment until a Deployer approves it
module "tacos" {
  source = "github.com/femiwiki/terraform-github-tacos?ref=v0.9.2"

  repository     = module.infra.name
  environments   = ["app", "aws", "database", "docker", "gcp", "github", "grafana", "healthchecks", "mariadb"]
  reviewer_teams = [github_team.deployer.id]
  # The provider's default, which these environments were created with
  can_admins_bypass = true
}

# A pull request's run uses its branch's workflow with the plan credentials,
# so only admins and the bots may create or push a branch here.
resource "github_repository_ruleset" "infra_branches" {
  name        = "branches"
  repository  = module.infra.name
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~ALL"]
      exclude = ["~DEFAULT_BRANCH"]
    }
  }

  rules {
    creation = true
    update   = true
  }

  bypass_actors {
    actor_id    = 5 # Repository admin
    actor_type  = "RepositoryRole"
    bypass_mode = "always"
  }

  dynamic "bypass_actors" {
    for_each = data.github_app.infra_branch_pushers
    content {
      actor_id    = tonumber(bypass_actors.value.id)
      actor_type  = "Integration"
      bypass_mode = "always"
    }
  }
}

# femiwiki-pat-owner opens the bump pull requests and brings branches up to date
data "github_app" "infra_branch_pushers" {
  for_each = toset(["dependabot", "femiwiki-pat-owner"])
  slug     = each.key
}

moved {
  from = github_repository_environment.infra
  to   = module.tacos.github_repository_environment.this
}

# The swap's replica job, unreviewed: it stops for a Deployer at
# database above before anything is promoted.
resource "github_repository_environment" "database_replica" {
  repository  = module.infra.name
  environment = "database-replica"

  deployment_branch_policy {
    protected_branches     = true
    custom_branch_policies = false
  }
}
