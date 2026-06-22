###############################################################################
# FinCorp — Production Environment
# Wires together ECR, CodeArtifact, RDS, and Backup modules
###############################################################################

terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Remote state — replace bucket/key/region with your values
  backend "s3" {
    bucket         = "fincorp-terraform-state"
    key            = "prod/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "fincorp-terraform-locks"
  }
}

provider "aws" {
  region = var.primary_region
  default_tags {
    tags = local.common_tags
  }
}

# Secondary provider for DR resources in us-west-2
provider "aws" {
  alias  = "dr"
  region = var.dr_region
  default_tags {
    tags = local.common_tags
  }
}

locals {
  common_tags = {
    Project     = "immutable-pipeline"
    Environment = var.environment
    ManagedBy   = "terraform"
    Owner       = "platform-team"
    CostCenter  = "fincorp-engineering"
  }
}

###############################################################################
# IAM — GitHub Actions OIDC Role (no long-lived keys)
###############################################################################

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_role" "github_actions_cicd" {
  name = "fincorp-github-actions-cicd"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "GitHubOIDC"
      Effect = "Allow"
      Principal = {
        Federated = data.aws_iam_openid_connect_provider.github.arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        }
        StringLike = {
          "token.actions.githubusercontent.com:sub" = "repo:${var.github_repo}:*"
        }
      }
    }]
  })

  tags = { Name = "fincorp-github-actions-cicd" }
}

resource "aws_iam_role_policy" "cicd_ecr" {
  name = "cicd-ecr-access"
  role = aws_iam_role.github_actions_cicd.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ECRAuth"
        Effect = "Allow"
        Action = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "ECRReadWrite"
        Effect = "Allow"
        Action = [
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeImages",
          "ecr:DescribeImageScanFindings",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:ListImages",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
        ]
        Resource = module.ecr.repository_arn
      }
    ]
  })
}

resource "aws_iam_role_policy" "cicd_codeartifact" {
  name = "cicd-codeartifact-access"
  role = aws_iam_role.github_actions_cicd.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CodeArtifactToken"
        Effect = "Allow"
        Action = [
          "codeartifact:GetAuthorizationToken",
          "codeartifact:GetRepositoryEndpoint",
          "codeartifact:ReadFromRepository",
        ]
        Resource = "*"
      },
      {
        Sid      = "STSBearer"
        Effect   = "Allow"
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
# ECR Module
###############################################################################

module "ecr" {
  source = "../../modules/ecr"

  repository_name = "fincorp-api"
  cicd_role_arns  = [aws_iam_role.github_actions_cicd.arn]

  tags = local.common_tags
}

###############################################################################
# CodeArtifact Module
###############################################################################

module "codeartifact" {
  source = "../../modules/codeartifact"

  domain_name    = "fincorp"
  cicd_role_arns = [aws_iam_role.github_actions_cicd.arn]

  tags = local.common_tags
}

###############################################################################
# RDS Module (us-east-1 primary)
###############################################################################

module "rds" {
  source = "../../modules/rds"

  identifier        = "fincorp-primary"
  db_name           = var.db_name
  db_username       = var.db_username
  db_password       = var.db_password
  vpc_id            = var.primary_vpc_id
  subnet_ids        = var.primary_subnet_ids
  allowed_cidr_blocks = var.allowed_cidr_blocks

  tags = local.common_tags
}

###############################################################################
# Backup Module (cross-region us-east-1 → us-west-2)
###############################################################################

module "backup" {
  source = "../../modules/backup"

  primary_vault_name = "fincorp-primary-vault"
  dr_vault_name      = "fincorp-dr-vault"
  dr_region          = var.dr_region
  rds_arn            = module.rds.db_instance_arn

  providers = {
    aws    = aws
    aws.dr = aws.dr
  }

  tags = local.common_tags
}
