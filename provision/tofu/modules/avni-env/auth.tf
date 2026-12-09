# ---------------------------------------------------------------------------
# Cognito — off by default. The environment starts closed and stays closed.
#
# B1 (AVNI_IDP_TYPE=none) is decided and every run uses it, so auth ordering is
# simply F4 (open the deploy path and the allowlist) then B1. There is no
# cutover to stage.
#
# B2 — the auth-cost measurement a pool here would serve — is deferred BY
# CHOICE. The reason recorded here previously was wrong and is worth correcting
# rather than repeating: it is not that the simulation strips Cognito, because
# AUTH_MODE=cognito is live behind a flag with its own CognitoHelper, and the
# harness records B2 as available. It is that the measurement can be taken
# whenever it is wanted, and never passing through an open posture is worth
# more than taking it early.
#
# When it is wanted it runs here, not against staging or prerelease: an offset
# measured on a different instance class against a different dataset is not the
# offset this environment's results need adjusting by. Set enable_cognito,
# provision users, take the two runs, unset it.
#
# Retained because it costs nothing to keep and makes that a flag flip.
#
# Schema attributes are immutable once the pool exists. Getting them wrong
# means replacing the pool, so they mirror production's exactly.
# ---------------------------------------------------------------------------

resource "aws_cognito_user_pool" "this" {
  count = var.enable_cognito ? 1 : 0

  name = local.name

  # Everything below matches production's pool (prod-openchs, read 9 Dec 2026), because the VAPT
  # environment exists to test what production exposes: sign-in, recovery, MFA enrolment and the
  # messages users receive. Two differences remain, both forced by the account:
  #   - email is sent by Cognito's default sender; production sends through its own SES identity
  #     for samanvayfoundation.org, which this account does not hold.
  #   - SMS goes through this account's SNS, which is in the SMS sandbox: codes reach verified
  #     numbers only.
  user_pool_tier = "LITE"

  admin_create_user_config {
    allow_admin_create_user_only = true
    invite_message_template {
      email_subject = "Your temporary Avni password"
      email_message = "Your Avni username is {username} and temporary password is {####}. "
      sms_message   = "Your Avni username is {username} and temporary password is {####}. "
    }
  }

  password_policy {
    minimum_length                   = 8
    require_lowercase                = false
    require_numbers                  = false
    require_symbols                  = false
    require_uppercase                = false
    temporary_password_validity_days = 90
  }

  verification_message_template {
    default_email_option = "CONFIRM_WITH_CODE"
    email_subject        = "Your verification code"
    email_message        = "Your verification code is {####}. "
    sms_message          = "Your Avni verification code is {####}. "
  }

  auto_verified_attributes = ["phone_number"]

  # Optional SMS MFA, remembered devices challenged on first use.
  mfa_configuration = "OPTIONAL"
  sms_configuration {
    external_id    = "${local.name}-cognito-sms"
    sns_caller_arn = aws_iam_role.cognito_sms[0].arn
    sns_region     = data.aws_region.current.region
  }

  device_configuration {
    challenge_required_on_new_device      = true
    device_only_remembered_on_user_prompt = false
  }

  # Production has no recovery setting, which Cognito treats as the legacy order: a verified phone
  # number first, then a verified email. The provider cannot express "none", so this states it.
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_phone_number"
      priority = 1
    }
    recovery_mechanism {
      name     = "verified_email"
      priority = 2
    }
  }

  dynamic "schema" {
    for_each = [
      "organisationId", "organisationName", "catchmentId",
      "isUser", "isAdmin", "isOrganisationAdmin",
      # Set on every user avni-server creates (CognitoIdpService) and read back from the token
      # (CognitoAuthServiceImpl); without it, creating a user through Avni fails. Added in place --
      # Cognito allows adding custom attributes to a pool, never removing them.
      "userUUID",
    ]
    content {
      name                = schema.value
      attribute_data_type = "String"
      mutable             = true
      # AWS reads an unconstrained String attribute back with an empty constraints block; without
      # this the plan proposes removing every attribute on each run.
      string_attribute_constraints {}
    }
  }

  tags = { Name = local.name }
}

locals {
  # Attribute permissions, as production's two clients have them.
  cognito_standard_attributes = [
    "address", "birthdate", "email", "family_name", "gender", "given_name", "locale", "middle_name",
    "name", "nickname", "phone_number", "picture", "preferred_username", "profile", "updated_at",
    "website", "zoneinfo",
  ]
  cognito_custom_attributes = [
    "custom:catchmentId", "custom:isAdmin", "custom:isOrganisationAdmin", "custom:isUser",
    "custom:organisationId", "custom:organisationName", "custom:userUUID",
  ]
}

# The client avni-server advertises at /idp-details, and so the one avni-client and avni-webapp
# sign in with. Settings as production's openchs client.
resource "aws_cognito_user_pool_client" "this" {
  count = var.enable_cognito ? 1 : 0

  name         = "openchs"
  user_pool_id = aws_cognito_user_pool.this[0].id

  explicit_auth_flows = var.cognito_explicit_auth_flows

  id_token_validity      = 60
  access_token_validity  = 60
  refresh_token_validity = 30
  token_validity_units {
    id_token      = "minutes"
    access_token  = "minutes"
    refresh_token = "days"
  }
  auth_session_validity         = 3
  prevent_user_existence_errors = "LEGACY"
  enable_token_revocation       = false

  # Production's openchs client leaves read permissions unset and lets users write only the
  # standard attributes -- not custom:isAdmin and the rest, which only avni-server's admin calls set.
  write_attributes = sort(local.cognito_standard_attributes)
}

# Production's second client. Nothing advertises it, but it exists in production's pool and is
# usable by anyone who learns its id, so it is part of what a test should find.
resource "aws_cognito_user_pool_client" "webapp" {
  count = var.enable_cognito ? 1 : 0

  name                    = "openchs-webapp"
  user_pool_id            = aws_cognito_user_pool.this[0].id
  refresh_token_validity  = 30
  auth_session_validity   = 3
  enable_token_revocation = false

  read_attributes  = sort(concat(local.cognito_standard_attributes, local.cognito_custom_attributes, ["email_verified", "phone_number_verified"]))
  write_attributes = sort(concat(local.cognito_standard_attributes, local.cognito_custom_attributes))
}

# Cognito sends SMS (MFA codes, verification, invitations) by assuming this role.

resource "aws_iam_role" "cognito_sms" {
  count = var.enable_cognito ? 1 : 0
  name  = "${local.name}-cognito-sms"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cognito-idp.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "sts:ExternalId" = "${local.name}-cognito-sms" } }
    }]
  })
}

resource "aws_iam_role_policy" "cognito_sms" {
  count = var.enable_cognito ? 1 : 0
  name  = "sns-publish"
  role  = aws_iam_role.cognito_sms[0].id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sns:Publish", Resource = "*" }]
  })
}
