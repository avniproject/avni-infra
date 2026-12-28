output "base_url" {
  description = "avni-server and avni-webapp."
  value       = module.avni_env.base_url
}

output "integration_url" {
  description = "The integration admin app."
  value       = module.avni_env.integration_url
}

output "app_hostname_urls" {
  description = "Tanuh's physician webapp, by name."
  value       = module.avni_env.app_hostname_urls
}

output "reporting_urls" {
  description = "Tanuh's Superset, by name."
  value       = module.avni_env.reporting_urls
}

output "zone_name_servers" {
  description = "The zone's name servers, delegated from avniproject.org in the management account."
  value       = module.avni_env.zone_name_servers
}

output "instance_ids" {
  description = "Role to instance ID. Ansible finds hosts by tag; this is for a person debugging the tunnel."
  value       = module.avni_env.instance_ids
}

output "instance_connect_endpoint_id" {
  description = "Needed by the Ansible ProxyCommand when addressing hosts by instance ID."
  value       = module.avni_env.instance_connect_endpoint_id
}

output "db_endpoint" {
  description = "Database endpoint, host:port."
  value       = module.avni_env.db_endpoint
}

output "db_master_secret_arn" {
  description = "Secrets Manager ARN holding the generated master password. The password never enters OpenTofu state; Ansible reads it at run time."
  value       = module.avni_env.db_master_secret_arn
}

output "bucket" {
  description = "Environment bucket: deployables/ for builds."
  value       = module.avni_env.bucket
}

output "media_bucket" {
  description = "avni-server's media bucket."
  value       = module.avni_env.media_bucket
}

output "cognito_user_pool_id" {
  description = "Cognito user pool for sign-in."
  value       = module.avni_env.cognito_user_pool_id
}

output "cognito_client_id" {
  description = "Cognito app client used by avni-client and avni-webapp."
  value       = module.avni_env.cognito_client_id
}

output "web_acl_arn" {
  description = "WAF web ACL on the load balancer."
  value       = module.avni_env.web_acl_arn
}
