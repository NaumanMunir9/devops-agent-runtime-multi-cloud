terraform {
  required_version = ">= 1.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
    google = {
      source  = "hashicorp/google"
      version = "~> 6.10"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # S3 backend — state stored per-environment
  # Override bucket name via -backend-config or environment-specific init
  backend "s3" {
    bucket  = "agent-runtime-tfstate"
    key     = "agent-runtime/terraform.tfstate"
    region  = "us-east-1"
    encrypt = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "agent-runtime"
      Environment = var.environment
      ManagedBy   = "terraform"
      Repository  = "devops-agent-runtime-multi-cloud"
    }
  }
}

provider "google" {
  project = var.gcp_project_id
  region  = var.gcp_region
}
