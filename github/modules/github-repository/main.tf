resource "github_repository" "repository" {
  name                      = var.name
  description               = var.description
  homepage_url              = var.homepage_url
  has_issues                = true
  allow_auto_merge          = true
  allow_update_branch       = true
  delete_branch_on_merge    = var.delete_branch_on_merge
  auto_init                 = var.fork_source == null
  fork                      = var.fork_source == null ? null : true
  source_owner              = try(var.fork_source.owner, null)
  source_repo               = try(var.fork_source.repo, null)
  archive_on_destroy        = true
  archived                  = var.archived
  topics                    = var.topics
  has_discussions           = false
  has_projects              = false
  has_wiki                  = false
  allow_merge_commit        = false
  allow_rebase_merge        = false
  squash_merge_commit_title = "PR_TITLE"

  lifecycle {
    ignore_changes = [pages]
  }

  # Free on public repositories; GitHub refuses the setting on an archived one
  dynamic "security_and_analysis" {
    for_each = var.archived ? [] : [1]
    content {
      secret_scanning {
        status = "enabled"
      }
      secret_scanning_push_protection {
        status = "enabled"
      }
    }
  }
}

resource "github_repository_pages" "pages" {
  count      = var.pages_build_type == null ? 0 : 1
  repository = github_repository.repository.name
  build_type = var.pages_build_type
  cname      = var.pages_cname

  dynamic "source" {
    for_each = var.pages_build_type == "legacy" ? [1] : []
    content {
      branch = "main"
      path   = "/"
    }
  }
}

resource "github_branch_default" "branch_default" {
  repository = github_repository.repository.name
  branch     = var.default_branch
}

locals {
  # Repo-specific checks plus the org-wide defaults (deduped).
  status_check_contexts = distinct(concat(
    var.required_status_checks_contexts,
    var.default_status_checks,
  ))
}

resource "github_branch_protection" "branch_protection" {
  count                   = length(var.patterns)
  repository_id           = github_repository.repository.node_id
  pattern                 = var.patterns[count.index]
  enforce_admins          = var.enforce_admins
  required_linear_history = true

  dynamic "required_status_checks" {
    for_each = length(local.status_check_contexts) > 0 ? [local.status_check_contexts] : []
    content {
      strict   = var.required_status_checks_strict
      contexts = required_status_checks.value
    }
  }

  dynamic "restrict_pushes" {
    for_each = length(var.push_allowances) > 0 ? [var.push_allowances] : []
    content {
      push_allowances = restrict_pushes.value
    }
  }

  dynamic "required_pull_request_reviews" {
    for_each = var.required_pull_request_reviews
    content {
      dismiss_stale_reviews           = required_pull_request_reviews.value["dismiss_stale_reviews"]
      require_code_owner_reviews      = required_pull_request_reviews.value["require_code_owner_reviews"]
      required_approving_review_count = required_pull_request_reviews.value["required_approving_review_count"]
    }
  }
}

resource "github_repository_ruleset" "kept_branches" {
  count       = length(var.kept_branches) > 0 ? 1 : 0
  name        = "kept branches"
  repository  = github_repository.repository.name
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = [for branch in var.kept_branches : "refs/heads/${branch}"]
      exclude = []
    }
  }

  rules {
    deletion         = true
    non_fast_forward = true
  }
}

resource "github_team_repository" "team_repository" {
  repository = github_repository.repository.name
  team_id    = "3688706"
  # "pull" (defaults) makes GitHub reject the team in CODEOWNERS
  permission = "push"
}

# Give push access to @translatewiki https://github.com/femiwiki/femiwiki/issues/91
resource "github_repository_collaborator" "repository_collaborator" {
  count      = var.collaborator ? 1 : 0
  repository = github_repository.repository.name
  username   = "translatewiki"
  permission = "push"
}

resource "github_repository_vulnerability_alerts" "vulnerability_alerts" {
  count      = var.archived ? 0 : 1
  repository = github_repository.repository.name
}

# A fork follows its source's dependencies by rebasing onto upstream releases,
# so Dependabot's security PRs would only widen its difference from upstream
resource "github_repository_dependabot_security_updates" "fork" {
  count      = var.fork_source == null ? 0 : 1
  repository = github_repository.repository.name
  enabled    = false
}
