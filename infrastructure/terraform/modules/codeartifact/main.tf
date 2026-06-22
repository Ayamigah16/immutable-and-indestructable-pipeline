###############################################################################
# AWS CodeArtifact — Domain + npm & pip Upstream Proxy Repositories
###############################################################################

###############################################################################
# Domain — top-level namespace for all FinCorp artifact repositories
###############################################################################

resource "aws_codeartifact_domain" "this" {
  domain         = var.domain_name
  encryption_key = var.kms_key_arn != "" ? var.kms_key_arn : null

  tags = merge(var.tags, { Name = var.domain_name })
}

###############################################################################
# npm — upstream proxy pointing to the public npmjs.com registry
###############################################################################

resource "aws_codeartifact_repository" "npm_upstream" {
  domain     = aws_codeartifact_domain.this.domain
  repository = "${var.domain_name}-npm-upstream"

  external_connections {
    external_connection_name = "public:npmjs"
  }

  tags = merge(var.tags, {
    Name     = "${var.domain_name}-npm-upstream"
    Registry = "npmjs"
  })
}

# Internal npm repo — developers/CI point here; packages cached from upstream
resource "aws_codeartifact_repository" "npm" {
  domain     = aws_codeartifact_domain.this.domain
  repository = "${var.domain_name}-npm"

  upstream {
    repository_name = aws_codeartifact_repository.npm_upstream.repository
  }

  tags = merge(var.tags, {
    Name     = "${var.domain_name}-npm"
    Registry = "npmjs"
  })
}

###############################################################################
# pip — upstream proxy pointing to the public PyPI registry
###############################################################################

resource "aws_codeartifact_repository" "pip_upstream" {
  domain     = aws_codeartifact_domain.this.domain
  repository = "${var.domain_name}-pip-upstream"

  external_connections {
    external_connection_name = "public:pypi"
  }

  tags = merge(var.tags, {
    Name     = "${var.domain_name}-pip-upstream"
    Registry = "pypi"
  })
}

# Internal pip repo — developers/CI point here; packages cached from upstream
resource "aws_codeartifact_repository" "pip" {
  domain     = aws_codeartifact_domain.this.domain
  repository = "${var.domain_name}-pip"

  upstream {
    repository_name = aws_codeartifact_repository.pip_upstream.repository
  }

  tags = merge(var.tags, {
    Name     = "${var.domain_name}-pip"
    Registry = "pypi"
  })
}

###############################################################################
# Domain permissions policy — allow CI/CD roles to get tokens and read packages
###############################################################################

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

resource "aws_codeartifact_domain_permissions_policy" "this" {
  domain = aws_codeartifact_domain.this.domain

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCICDGetToken"
        Effect = "Allow"
        Principal = {
          AWS = var.cicd_role_arns
        }
        Action = [
          "codeartifact:GetAuthorizationToken",
          "codeartifact:GetDomainPermissionsPolicy",
          "codeartifact:ListRepositoriesInDomain",
          "codeartifact:DescribeDomain",
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowSTSBearer"
        Effect = "Allow"
        Principal = {
          AWS = var.cicd_role_arns
        }
        Action   = ["sts:GetServiceBearerToken"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "sts:AWSServiceName" = "codeartifact.amazonaws.com"
          }
        }
      }
    ]
  })
}

###############################################################################
# Repository permissions — grant read/write access to internal repos
###############################################################################

resource "aws_codeartifact_repository_permissions_policy" "npm" {
  domain     = aws_codeartifact_domain.this.domain
  repository = aws_codeartifact_repository.npm.repository

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowCICD"
      Effect = "Allow"
      Principal = { AWS = var.cicd_role_arns }
      Action = [
        "codeartifact:ReadFromRepository",
        "codeartifact:GetRepositoryEndpoint",
        "codeartifact:ListPackages",
        "codeartifact:PublishPackageVersion",
      ]
      Resource = "*"
    }]
  })
}

resource "aws_codeartifact_repository_permissions_policy" "pip" {
  domain     = aws_codeartifact_domain.this.domain
  repository = aws_codeartifact_repository.pip.repository

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowCICD"
      Effect = "Allow"
      Principal = { AWS = var.cicd_role_arns }
      Action = [
        "codeartifact:ReadFromRepository",
        "codeartifact:GetRepositoryEndpoint",
        "codeartifact:ListPackages",
        "codeartifact:PublishPackageVersion",
      ]
      Resource = "*"
    }]
  })
}
