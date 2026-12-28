check-web-zip-path:
ifndef web_zip_path
	$(error web_zip_path is undefined)
endif

check-app-zip-path:
ifndef app_zip_path
	$(error app_zip_path is undefined)
endif

check-image-tag:
ifndef image_tag
	$(error image_tag is undefined)
endif

check-autopilot-zip-path:
ifndef autopilot_zip_path
	$(error autopilot_zip_path is undefined)
endif

check-vault-pwd-file:
ifndef VAULT_PASSWORD_FILE
	$(error VAULT_PASSWORD_FILE is undefined)
endif

check-keycloak-setup-pwd:
ifndef keycloak_db_password
	$(error keycloak_db_password is undefined)
endif
ifndef keycloak_admin_pwd
	$(error keycloak_admin_pwd is undefined)
endif
ifndef keycloak_admin_api_secret
	$(error keycloak_admin_api_secret is undefined)
endif

check-minio-setup-pwd:
ifndef minio_root_user
	$(error minio_root_user is undefined)
endif
ifndef minio_root_password
	$(error minio_root_password is undefined)
endif
ifndef minio_upload_user
	$(error minio_upload_user is undefined)
endif
ifndef minio_upload_password
	$(error minio_upload_password is undefined)
endif

avni-local: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook vagrant_avni_servers.yml -i inventory/vagrant_local  --vault-password-file ${VAULT_PASSWORD_FILE}

int-local: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook vagrant_integration_servers.yml -i inventory/vagrant_local  --vault-password-file ${VAULT_PASSWORD_FILE}

keycloak-local:
	ansible-playbook site.yml --tags=keycloak -i inventory/vagrant_local --vault-password-file ${VAULT_PASSWORD_FILE}

keycloak-staging: check-keycloak-setup-pwd
	KEYCLOAK_DB_PASSWORD=$(keycloak_db_password) KEYCLOAK_ADMIN_PWD=$(keycloak_admin_pwd) KEYCLOAK_ADMIN_API_SECRET=$(keycloak_admin_api_secret) ansible-playbook staging_keycloak_servers.yml --tags=keycloak -i inventory/staging

keycloak-onpremise: check-keycloak-setup-pwd
	KEYCLOAK_DB_PASSWORD=$(keycloak_db_password) KEYCLOAK_ADMIN_PWD=$(keycloak_admin_pwd) KEYCLOAK_ADMIN_API_SECRET=$(keycloak_admin_api_secret) ansible-playbook onpremise_keycloak_servers.yml --tags=keycloak -i inventory/onpremise

minio-staging: check-minio-setup-pwd
	MINIO_ROOT_USER=$(minio_root_user) MINIO_ROOT_PASSWORD=$(minio_root_password) MINIO_UPLOAD_USER=$(minio_upload_user) MINIO_UPLOAD_PASSWORD=$(minio_upload_password) ansible-playbook staging_minio_servers.yml -i inventory/staging

minio-onpremise: check-minio-setup-pwd
	MINIO_ROOT_USER=$(minio_root_user) MINIO_ROOT_PASSWORD=$(minio_root_password) MINIO_UPLOAD_USER=$(minio_upload_user) MINIO_UPLOAD_PASSWORD=$(minio_upload_password) ansible-playbook onpremise_minio_servers.yml -i inventory/onpremise

avni-staging: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook staging_avni_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"application_user":"avni-server-user","java_apt_package":"openjdk-21-jdk"}'

avni-prerelease: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook prerelease_avni_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"application_user":"avni-server-user","java_apt_package":"openjdk-21-jdk"}'

avni-prod: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook prod_avni_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"application_user":"avni-server-user","java_apt_package":"openjdk-21-jdk"}'

avni-onpremise: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook onpremise_avni_servers.yml -i inventory/onpremise  --vault-password-file ${VAULT_PASSWORD_FILE}

rwb-staging: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook rwb_staging_avni_servers.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"application_user":"avni-server-user"}'

rwb-prod: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook rwb_prod_avni_servers.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"application_user":"avni-server-user"}'

configure-reverse-proxy:
	ansible-playbook reverse_proxy_server.yml -i inventory/onpremise

int-staging: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook staging_integration_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}

int-prerelease: check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook prerelease_integration_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}

int-prod: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook prod_integration_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}

int-rwb_staging: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook rwb_staging_integration_servers.yml -i inventory/rwb_staging_integration_servers  --vault-password-file ${VAULT_PASSWORD_FILE}

int-rwb_prod: check-web-zip-path check-app-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook rwb_prod_integration_servers.yml -i inventory/rwb_prod_integration_servers  --vault-password-file ${VAULT_PASSWORD_FILE}

rules-server-onpremise: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=rules-server.tgz ansible-playbook onpremise_rules_server.yml -i inventory/onpremise  --vault-password-file ${VAULT_PASSWORD_FILE}

rules-server-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=rules-server.tgz ansible-playbook staging_rules_server.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}

rules-server-prerelease: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=rules-server.tgz ansible-playbook prerelease_rules_server.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}

rules-server-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=rules-server.tgz ansible-playbook prod_rules_server.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}

rules-server-rwb-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=rules-server.tgz ansible-playbook rwb_staging_rules_server.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE}

rules-server-rwb-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=rules-server.tgz ansible-playbook rwb_prod_rules_server.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE}

decrypt: check-vault-pwd-file
	cp group_vars/prod-secret-vars.yml.enc group_vars/prod-secret-vars.yml
	cp group_vars/staging-secret-vars.yml.enc group_vars/staging-secret-vars.yml
	cp group_vars/prerelease-secret-vars.yml.enc group_vars/prerelease-secret-vars.yml
	cp group_vars/vagrant-secret-vars.yml.enc group_vars/vagrant-secret-vars.yml
	cp group_vars/onpremise-secret-vars.yml.enc group_vars/onpremise-secret-vars.yml
	cp group_vars/rwb_staging-secret-vars.yml.enc group_vars/rwb_staging-secret-vars.yml
	cp group_vars/rwb_prod-secret-vars.yml.enc group_vars/rwb_prod-secret-vars.yml
	ansible-vault decrypt group_vars/prod-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault decrypt group_vars/staging-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault decrypt group_vars/prerelease-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault decrypt group_vars/vagrant-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault decrypt group_vars/onpremise-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault decrypt group_vars/rwb_staging-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault decrypt group_vars/rwb_prod-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}

decrypt_env: check-vault-pwd-file
	cp group_vars/$(env)-secret-vars.yml.enc group_vars/$(env)-secret-vars.yml
	ansible-vault decrypt group_vars/$(env)-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}

encrypt: check-vault-pwd-file
	ansible-vault encrypt group_vars/prod-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault encrypt group_vars/staging-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault encrypt group_vars/prerelease-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault encrypt group_vars/vagrant-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault encrypt group_vars/onpremise-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault encrypt group_vars/rwb_staging-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	ansible-vault encrypt group_vars/rwb_prod-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	cp group_vars/prod-secret-vars.yml group_vars/prod-secret-vars.yml.enc
	cp group_vars/staging-secret-vars.yml group_vars/staging-secret-vars.yml.enc
	cp group_vars/prerelease-secret-vars.yml group_vars/prerelease-secret-vars.yml.enc
	cp group_vars/vagrant-secret-vars.yml group_vars/vagrant-secret-vars.yml.enc
	cp group_vars/onpremise-secret-vars.yml group_vars/onpremise-secret-vars.yml.enc
	cp group_vars/rwb_staging-secret-vars.yml group_vars/rwb_staging-secret-vars.yml.enc
	cp group_vars/rwb_prod-secret-vars.yml group_vars/rwb_prod-secret-vars.yml.enc

encrypt_env: check-vault-pwd-file
	ansible-vault encrypt group_vars/$(env)-secret-vars.yml --vault-password-file ${VAULT_PASSWORD_FILE}
	cp group_vars/$(env)-secret-vars.yml group_vars/$(env)-secret-vars.yml.enc

drop-all-decrypted-files:
	rm -f group_vars/prod-secret-vars.yml
	rm -f group_vars/staging-secret-vars.yml
	rm -f group_vars/prerelease-secret-vars.yml
	rm -f group_vars/vagrant-secret-vars.yml
	rm -f group_vars/onpremise-secret-vars.yml
	rm -f group_vars/rwb_staging-secret-vars.yml
	rm -f group_vars/rwb_prod-secret-vars.yml

etl-onpremise: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook onpremise_etl_servers.yml -i inventory/onpremise  --vault-password-file ${VAULT_PASSWORD_FILE}

etl-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook staging_etl_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}

etl-prerelease: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook prerelease_etl_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}

etl-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook prod_etl_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}

etl-rwb-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook rwb_staging_etl_servers.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"java_apt_package":"openjdk-17-jdk"}'

etl-rwb-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook rwb_prod_etl_servers.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"java_apt_package":"openjdk-17-jdk"}'

metabase-onpremise:
	ansible-playbook onpremise_metabase_servers.yml -i inventory/onpremise  --vault-password-file ${VAULT_PASSWORD_FILE}

metabase-staging: check-vault-pwd-file
	ansible-playbook staging_metabase_servers.yml -i inventory/staging --vault-password-file ${VAULT_PASSWORD_FILE}

metabase-prod: check-vault-pwd-file
	ansible-playbook prod_metabase_servers.yml -i inventory/prod --vault-password-file ${VAULT_PASSWORD_FILE}

# The certificate and visitor address settings in nginx on the production Superset server. No secrets needed.
superset-nginx-prod:
	ansible-playbook prod_superset_servers.yml -i inventory/prod $(EXTRA_ARGS)

# Tanuh-branded Superset deployment (second reporting container on the same
# Tanuh EC2 as Metabase, port 8088). Image tag is consumed from the external
# build repo and pinned in group_vars/tanuh_superset_docker_vars.yml.
# First run does the metadata-DB init (db upgrade -> create-admin -> init);
# those tasks are idempotent on re-runs. Skip them on routine redeploys with
# `EXTRA_ARGS="--skip-tags superset_init"`.
tanuh-superset-prod: check-vault-pwd-file
	@TAG=$$(sed -n 's/.*tanuh_superset_image_tag:[^"]*"\([^"]*\)".*/\1/p' group_vars/tanuh_superset_docker_vars.yml); \
	echo "Verifying ECR image avniproject/tanuh-superset:$$TAG is present..."; \
	aws ecr describe-images --region ap-south-1 \
		--repository-name avniproject/tanuh-superset \
		--image-ids imageTag=$$TAG > /dev/null \
		|| (echo "Image tag $$TAG not found in ECR. Build/push it first (tag push v<VERSION> in avniproject/tanuh-superset)." && exit 1)
	ansible-playbook prod_tanuh_superset_servers.yml -i inventory/prod --vault-password-file ${VAULT_PASSWORD_FILE} $(EXTRA_ARGS)

# Tanuh webapp (Vite SPA) deployment.
# Runs only the `tanuh_webapp` tagged tasks against the same Tanuh EC2 host as
# the Metabase playbook, so it doesn't re-touch the Metabase container.
# AWS wiring (ACM cert / TG / listener / Route53) is one-shot — run
# `bash ../tanuh-webapp/aws_alb_setup.sh` once before the first deploy.
# use `make tanuh-webapp-prod EXTRA_ARGS='-e tanuh_webapp_git_ref=develop'` when you want to deploy by a different branch
# Launchpad signup page + service (forms.avniproject.org) on the reporting
# host. ONE instance: validate it against the UAT Avni org, then switch the
# same deployment to the live org. AWS wiring (ACM cert / target group /
# listener rule / Route53) is one-shot — run
# `bash ../launchpad-forms/aws_alb_setup.sh` once before the first deploy.
#
# Points the live host at the Avni Launchpad UAT org, tracking `main`, with the
# smoke-test captcha bypass enabled. Use for the spec §11 matrix.
launchpad-forms-uat-org: check-vault-pwd-file
	ansible-playbook prod_launchpad_forms_servers.yml -i inventory/prod \
		--vault-password-file ${VAULT_PASSWORD_FILE} \
		--tags launchpad_forms \
		-e launchpad_forms_avni_org=uat \
		-e launchpad_forms_git_ref=main $(EXTRA_ARGS)

# Switches the same host to the live Avni Launchpad org at the pinned release
# tag, with the captcha bypass off and the liveness ping on. Rollback is the
# previous tag plus a re-run.
# NOTE: purge the dead-letter JSONL before this switch — any line left from
# UAT-org testing would be replayed into the live funnel as a real applicant.
launchpad-forms-prod: check-vault-pwd-file
	ansible-playbook prod_launchpad_forms_servers.yml -i inventory/prod \
		--vault-password-file ${VAULT_PASSWORD_FILE} \
		--tags launchpad_forms $(EXTRA_ARGS)

tanuh-webapp-prod:
	ansible-playbook prod_tanuh_webapp_servers.yml -i inventory/prod \
		--tags tanuh_webapp $(EXTRA_ARGS)

# UAT physician app on the SAME Tanuh EC2 host (uat-tanuh.avniproject.org, :8081).
# Deploys ONLY the tanuh_webapp_uat-tagged role application; the prod webapp and
# Metabase are never touched (the UAT role is guarded by `when: 'tanuh_webapp_uat'
# in ansible_run_tags`, so prod/untagged runs skip it). AWS wiring is one-shot —
# run once before the first UAT deploy:
#   WEBAPP_HOSTNAME=uat-tanuh.avniproject.org TG_NAME=tanuh-webapp-uat TG_PORT=8081 LISTENER_PRIORITY=32 bash ../tanuh-webapp/aws_alb_setup.sh
# UAT tracks main; override with EXTRA_ARGS='-e tanuh_webapp_git_ref=<ref>'.
tanuh-webapp-uat:
	ansible-playbook prod_tanuh_webapp_servers.yml -i inventory/prod \
		--tags tanuh_webapp_uat $(EXTRA_ARGS)

metabase-schedule-protection: check-vault-pwd-file
	ansible-playbook -i inventory/staging staging_metabase_servers.yml --tags "metabase_db_trigger_2" --vault-password-file ${VAULT_PASSWORD_FILE}

jasper-rwb-staging: check-vault-pwd-file
	ansible-playbook rwb_jasperserver_servers.yml -i inventory/rwb_staging --vault-password-file ${VAULT_PASSWORD_FILE}

# avniproject/avni-data-feed#7. No vault file: the data-feed host holds no secrets.
deploy-data-feed-staging: check-image-tag
	ansible-playbook staging_data_feed_servers.yml -i inventory/staging --extra-vars 'data_feed_image_tag=$(image_tag)'

deploy-etl-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"deploy_app_name":"etl","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-etl-user","deploy_app_env":"staging","deploy_app_role":"etl_appserver","deploy_app_env_vars_file":"group_vars/staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/staging-secret-vars.yml.enc"}'

deploy-etl-prerelease: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE} \
	--extra-vars '{"deploy_app_name":"etl","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-etl-user","deploy_app_env":"prerelease","deploy_app_role":"etl_appserver","deploy_app_env_vars_file":"group_vars/prerelease_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prerelease-secret-vars.yml.enc"}'

deploy-etl-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"etl","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-etl-user","deploy_app_env":"prod","deploy_app_role":"etl_appserver","deploy_app_env_vars_file":"group_vars/prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prod-secret-vars.yml.enc"}'

deploy-etl-rwb-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"etl","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-etl-user","deploy_app_env":"rwb_staging","deploy_app_role":"etl_appserver","deploy_app_env_vars_file":"group_vars/rwb_staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_staging-secret-vars.yml.enc"}'

deploy-etl-rwb-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=etl-1.0.0-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"etl","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-etl-user","deploy_app_env":"rwb_prod","deploy_app_role":"etl_appserver","deploy_app_env_vars_file":"group_vars/rwb_prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_prod-secret-vars.yml.enc"}'

deploy-int-server-prerelease: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"webservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"prerelease","deploy_app_role":"int_appserver","deploy_app_env_vars_file":"group_vars/prerelease_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prerelease-secret-vars.yml.enc"}'

deploy-int-server-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"webservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"staging","deploy_app_role":"int_appserver","deploy_app_env_vars_file":"group_vars/staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/staging-secret-vars.yml.enc"}'

deploy-int-server-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"webservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"prod","deploy_app_role":"int_appserver","deploy_app_env_vars_file":"group_vars/prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prod-secret-vars.yml.enc"}'

deploy-int-server-rwb-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"rwb_staging","deploy_app_role":"int_appserver","deploy_app_env_vars_file":"group_vars/rwb_staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_staging-secret-vars.yml.enc"}'

deploy-int-server-rwb-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=integrator-0.0.2-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"rwb_prod","deploy_app_role":"int_appserver","deploy_app_env_vars_file":"group_vars/rwb_prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_prod-secret-vars.yml.enc"}'

deploy-int-webapp-prerelease: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"webservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"prerelease","deploy_app_role":"int_web","deploy_app_env_vars_file":"group_vars/prerelease_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prerelease-secret-vars.yml.enc"}'

deploy-int-webapp-staging: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"webservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"staging","deploy_app_role":"int_web","deploy_app_env_vars_file":"group_vars/staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/staging-secret-vars.yml.enc"}'

deploy-int-webapp-prod: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"webservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"prod","deploy_app_role":"int_web","deploy_app_env_vars_file":"group_vars/prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prod-secret-vars.yml.enc"}'

deploy-int-webapp-rwb-staging: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"rwb_staging","deploy_app_role":"int_web","deploy_app_env_vars_file":"group_vars/rwb_staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_staging-secret-vars.yml.enc"}'

deploy-int-webapp-rwb-prod: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"int","deploy_app_hosts":"etlservers","deploy_app_remote_user":"avni-int-user","deploy_app_env":"rwb_prod","deploy_app_role":"int_web","deploy_app_env_vars_file":"group_vars/rwb_prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_prod-secret-vars.yml.enc"}'

deploy-avni-server-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"install_jdk":"true","java_apt_package":"openjdk-21-jdk","deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"staging","deploy_app_role":"avni_appserver","deploy_app_env_vars_file":"group_vars/staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/staging-secret-vars.yml.enc"}'

deploy-avni-server-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"install_jdk":"true","java_apt_package":"openjdk-21-jdk","deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"prod","deploy_app_role":"avni_appserver","deploy_app_env_vars_file":"group_vars/prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prod-secret-vars.yml.enc"}'

deploy-avni-server-prerelease: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"install_jdk":"true","java_apt_package":"openjdk-21-jdk","deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"prerelease","deploy_app_role":"avni_appserver","deploy_app_env_vars_file":"group_vars/prerelease_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prerelease-secret-vars.yml.enc"}'

deploy-avni-server-rwb-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"install_jdk":"true","java_apt_package":"openjdk-21-jdk","deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"rwb_staging","deploy_app_role":"avni_appserver","deploy_app_env_vars_file":"group_vars/rwb_staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_staging-secret-vars.yml.enc"}'

deploy-avni-server-rwb-prod: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=avni-server-0.0.1-SNAPSHOT.jar ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"install_jdk":"true","java_apt_package":"openjdk-21-jdk","deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"rwb_prod","deploy_app_role":"avni_appserver","deploy_app_env_vars_file":"group_vars/rwb_prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_prod-secret-vars.yml.enc"}'

deploy-avni-webapp-staging: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"staging","deploy_app_role":"avni_web","deploy_app_env_vars_file":"group_vars/staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/staging-secret-vars.yml.enc"}'

deploy-avni-webapp-prod: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"prod","deploy_app_role":"avni_web","deploy_app_env_vars_file":"group_vars/prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prod-secret-vars.yml.enc"}'

deploy-avni-webapp-prerelease: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}  \
	--extra-vars '{"deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"prerelease","deploy_app_role":"avni_web","deploy_app_env_vars_file":"group_vars/prerelease_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prerelease-secret-vars.yml.enc"}'

deploy-avni-webapp-rwb-staging: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
	--extra-vars '{"deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"rwb_staging","deploy_app_role":"avni_web","deploy_app_env_vars_file":"group_vars/rwb_staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_staging-secret-vars.yml.enc"}'

deploy-avni-webapp-rwb-prod: check-web-zip-path check-vault-pwd-file
	WEBAPP_ZIP_PATH=$(web_zip_path) WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/rwb_prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
	--extra-vars '{"deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"rwb_prod","deploy_app_role":"avni_web","deploy_app_env_vars_file":"group_vars/rwb_prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/rwb_prod-secret-vars.yml.enc"}'

deploy-avni-autopilot-staging: check-autopilot-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(autopilot_zip_path) APPLICATION_ZIP_FILE_NAME=avni-autopilot.tar.gz ansible-playbook deploy_app_to_servers.yml -i inventory/staging  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"autopilot","deploy_app_hosts":"aiservers","deploy_app_remote_user":"avni-autopilot-user","deploy_app_env":"staging","deploy_app_role":"avni_autopilot","deploy_app_env_vars_file":"group_vars/staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/staging-secret-vars.yml.enc"}' -v

deploy-avni-autopilot-prerelease: check-autopilot-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(autopilot_zip_path) APPLICATION_ZIP_FILE_NAME=avni-autopilot.tar.gz ansible-playbook deploy_app_to_servers.yml -i inventory/prerelease  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"autopilot","deploy_app_hosts":"aiservers","deploy_app_remote_user":"avni-autopilot-user","deploy_app_env":"prerelease","deploy_app_role":"avni_autopilot","deploy_app_env_vars_file":"group_vars/prerelease_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prerelease-secret-vars.yml.enc"}' -v

deploy-avni-autopilot-prod: check-autopilot-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(autopilot_zip_path) APPLICATION_ZIP_FILE_NAME=avni-autopilot.tar.gz ansible-playbook deploy_app_to_servers.yml -i inventory/prod  --vault-password-file ${VAULT_PASSWORD_FILE}  \
     --extra-vars '{"deploy_app_name":"autopilot","deploy_app_hosts":"aiservers","deploy_app_remote_user":"avni-autopilot-user","deploy_app_env":"prod","deploy_app_role":"avni_autopilot","deploy_app_env_vars_file":"group_vars/prod_vars.yml","deploy_app_env_secret_vars_file":"group_vars/prod-secret-vars.yml.enc"}' -v

deploy-snapshot-server-snapshot: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=snapshot-server.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/snapshot --vault-password-file ${VAULT_PASSWORD_FILE} \
     --extra-vars '{"deploy_app_name":"snapshot","deploy_app_hosts":"snapshotservers","deploy_app_remote_user":"snapshot-server-user","deploy_app_env":"snapshot","deploy_app_role":"snapshot_server","deploy_app_env_vars_file":"group_vars/snapshot_vars.yml","deploy_app_env_secret_vars_file":"group_vars/snapshot-secret-vars.yml.enc"}' -v

deploy-snapshot-server-staging: check-app-zip-path check-vault-pwd-file
	APPLICATION_ZIP_PATH=$(app_zip_path) APPLICATION_ZIP_FILE_NAME=snapshot-server.tgz ansible-playbook deploy_app_to_servers.yml -i inventory/staging --vault-password-file ${VAULT_PASSWORD_FILE} \
     --extra-vars '{"deploy_app_name":"snapshot","deploy_app_hosts":"snapshotservers","deploy_app_remote_user":"snapshot-server-user","deploy_app_env":"staging","deploy_app_role":"snapshot_server","deploy_app_env_vars_file":"group_vars/staging_vars.yml","deploy_app_env_secret_vars_file":"group_vars/staging-secret-vars.yml.enc"}' -v

# =============================================================================
# Load-test environment
#
# Plan: ../provision/OPENTOFU_LOADTEST_ENV_PLAN.md · issues #105, #108
#
# These targets hide the machinery deliberately, because more than one person
# has to use this environment. A team member should need nothing but a VERSION:
#
#     make loadtest-deploy-server VERSION=1.5.0
#
# The AWS profile is defaulted, hosts are discovered from tags rather than
# hardcoded (the environment is disposable, so instance IDs change), the SSH
# tunnel is wired by the inventory, and the jar comes from the environment's
# own bucket rather than from whoever happens to have one locally.
#
# These are NOT an alternative to CI — CI invokes them, exactly as
# deploy_as_service already runs `make deploy-avni-server-<env>`.
# =============================================================================

AVNI_AWS_PROFILE ?= avni-load-test
AVNI_AWS_REGION  ?= ap-south-1
LOADTEST_TF_DIR  ?= ../provision/tofu/envs/loadtest

# The database endpoint and the Secrets Manager ARN come from OpenTofu state,
# because that is where they are actually true. group_vars/loadtest_vars.yml
# references loadtest_db_host and loadtest_db_secret_name and defines neither
# -- without this the first task touching the database config fails on an
# undefined variable.
#
# Resolved inside the recipe and written to a JSON file, NOT held in a
# `$(shell ...)` make variable. That is not a style preference. With empty or
# missing state, `tofu output` prints a warning containing BACKTICKS --
# "define an output ... with the `output` keyword" -- make captures it into the
# variable, and the recipe shell then EXECUTES the backticked text. Observed:
# `/bin/sh: output: command not found`, and the emptiness check passed on the
# junk value instead of failing. Computing in the recipe keeps the text quoted
# and the failure legible.
#
# Plan task 6.3 (publish endpoints to SSM) is the longer-term answer; reading
# state keeps one source of truth until then.
# Recursive (=), not immediate (:=). LOADTEST_WORK is defined further down, and
# := would expand it to empty here -- producing /extra-vars.json and a
# "Read-only file system" error that says nothing about make variable ordering.
LOADTEST_VARS_JSON = $(LOADTEST_WORK)/extra-vars.json

# macOS forks Ansible workers, and boto3 inside a forked child crashes: the
# Objective-C runtime refuses to initialise after fork. It surfaces as
# "[ERROR]: A worker was found in a dead state" on whichever task first needs a
# lookup, naming neither AWS nor fork -- here it was the New Relic template,
# because that is where the SSM lookup is first used.
#
# Every credential this environment reads is a boto3 lookup (Secrets Manager
# for the database password, SSM for the New Relic key), so without this the
# playbook cannot get past its first secret. Set unconditionally rather than
# detected: the variable is meaningless on Linux, where CI runs.
LOADTEST_NR_PARAM       ?= /avni/loadtest/newrelic-license-key
LOADTEST_MEDIA_KEY_ID_PARAM ?= /avni/loadtest/media-access-key-id
LOADTEST_MEDIA_SECRET_PARAM ?= /avni/loadtest/media-secret-access-key
LOADTEST_SECRETS_SCRIPT := scripts/loadtest-extra-vars.py

# Kept, though it is not sufficient on its own: it suppresses the Obj-C
# initialiser check after fork, which is a DIFFERENT crash from the
# CoreFoundation/Network.framework segfault that forced secrets out of Ansible
# lookups and into scripts/loadtest-extra-vars.py. Cheap, and it removes one
# class of fork noise.
LOADTEST_ANSIBLE_ENV := OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES

# Vault is optional here, unlike every other environment. The load-test vars
# hold no secrets to encrypt -- the database password is read from Secrets
# Manager at run time -- so demanding a vault password file would be friction
# protecting nothing. Pass VAULT_PASSWORD_FILE and it is used; omit it and
# nothing breaks.
LOADTEST_VAULT_ARG = $(if $(VAULT_PASSWORD_FILE),--vault-password-file $(VAULT_PASSWORD_FILE),)
LOADTEST_BUCKET  ?= avni-loadtest-$(shell aws sts get-caller-identity --profile $(AVNI_AWS_PROFILE) --query Account --output text 2>/dev/null)
LOADTEST_INV     := inventory/loadtest/aws_ec2.yml
LOADTEST_WORK    := /tmp/avni-loadtest-deployables

# openjdk-21-jdk is passed explicitly here for the same reason every other
# avni-server target does it: the default in group_vars/basic_vars.yml is
# openjdk-8-jdk, --extra-vars is the only thing that overrides it, and a target
# written without it fails at first start with UnsupportedClassVersionError --
# which reads like a build problem rather than a missing variable.
# install_jdk is a JSON BOOLEAN, not the string "true". deploy_app_to_servers.yml
# gates the jdk role with `when: install_jdk`, and ansible-core 2.20 refuses a
# non-boolean conditional:
#
#   Conditional result (True) was derived from value of type 'str'
#   at "<CLI option '-e'>". Conditionals must have a boolean result.
#
# The configure play does not hit this because it includes the role
# unconditionally -- so the bug only appears on the deploy-only path, which is
# the one CI invokes. Every other environment's deploy target in this file still
# passes the string and is broken the same way on this Ansible version.
LOADTEST_COMMON_VARS := "install_jdk":true,"java_apt_package":"openjdk-21-jdk"

check-loadtest-version:
ifndef VERSION
	$(error VERSION is undefined. Try: make loadtest-deploy-server VERSION=1.5.0)
endif

# Credentials must be in the ENVIRONMENT, not merely available as a profile.
# tofu's KMS key provider cannot read --profile and cannot answer an MFA
# prompt, and the SSH ProxyCommand runs where there is no terminal to prompt
# on. One credential model for the whole environment avoids the class of bug
# where half the tooling resolves to a different identity than the other half.
check-loadtest-creds:
	@test -n "$$AWS_ACCESS_KEY_ID" || \
	  (echo "No AWS credentials in the environment."; \
	   echo "  . ../provision/scripts/aws-session.sh"; \
	   echo "It exports them, verifies the account, and refuses if it is not the load-test one."; exit 1)
	@aws sts get-caller-identity >/dev/null 2>&1 || \
	  (echo "Exported AWS credentials do not work — they may have expired."; \
	   echo "  . ../provision/scripts/aws-session.sh"; exit 1)

# Write the OpenTofu-derived values the playbooks need. group_vars references
# loadtest_db_host and loadtest_db_secret_name and defines neither, so without
# this the first task touching the database config dies on an undefined
# variable that names neither OpenTofu nor the environment.
check-loadtest-outputs: check-loadtest-creds
	@mkdir -p $(LOADTEST_WORK)
	@umask 077; set -e; \
	 rm -f $(LOADTEST_VARS_JSON); \
	 host=$$(tofu -chdir=$(LOADTEST_TF_DIR) output -raw db_endpoint 2>/dev/null || true); \
	 secret=$$(tofu -chdir=$(LOADTEST_TF_DIR) output -raw db_master_secret_arn 2>/dev/null || true); \
	 host=$${host%%:*}; \
	 case "$$host" in \
	   ""|*[!a-zA-Z0-9.-]*) \
	     echo "No usable db_endpoint in OpenTofu state — is the environment applied?"; \
	     echo "  tofu -chdir=$(LOADTEST_TF_DIR) apply"; \
	     exit 1 ;; \
	 esac; \
	 case "$$secret" in \
	   arn:aws:secretsmanager:*) ;; \
	   *) echo "No usable db_master_secret_arn in OpenTofu state."; exit 1 ;; \
	 esac; \
	 bucket=$$(tofu -chdir=$(LOADTEST_TF_DIR) output -raw media_bucket 2>/dev/null || true); \
	 case "$$bucket" in \
	   ""|None) echo "No media_bucket in state. syncDetails calls S3 and will fail without it."; \
	            echo "  set enable_media_bucket = true and apply"; exit 1 ;; \
	 esac; \
	 AVNI_DB_HOST="$$host" AVNI_DB_SECRET="$$secret" \
	 AVNI_NR_PARAM="$(LOADTEST_NR_PARAM)" AVNI_REGION="$(AVNI_AWS_REGION)" \
	 AVNI_MEDIA_BUCKET="$$bucket" \
	 AVNI_MEDIA_KEY_ID_PARAM="$(LOADTEST_MEDIA_KEY_ID_PARAM)" \
	 AVNI_MEDIA_SECRET_PARAM="$(LOADTEST_MEDIA_SECRET_PARAM)" \
	 python3 $(LOADTEST_SECRETS_SCRIPT) > $(LOADTEST_VARS_JSON); \
	 chmod 600 $(LOADTEST_VARS_JSON); \
	 echo "database: $$host"

# Kept as an alias so existing targets and muscle memory keep working.
check-loadtest-profile: check-loadtest-creds

## Show which hosts the dynamic inventory currently finds.
loadtest-hosts: check-loadtest-creds
	@$(LOADTEST_ANSIBLE_ENV) ansible-inventory -i $(LOADTEST_INV) --graph

## Collect the application-side parity report from the running host (9.12).
## Pairs with the AWS-side report OpenTofu renders on apply.
loadtest-parity: check-loadtest-creds
	@$(LOADTEST_ANSIBLE_ENV) AVNI_AWS_PROFILE=$(AVNI_AWS_PROFILE) \
	ansible-playbook loadtest_parity.yml -i $(LOADTEST_INV)

## Prove the tunnel works before blaming anything else.
loadtest-ping: check-loadtest-creds
	@$(LOADTEST_ANSIBLE_ENV) AVNI_AWS_PROFILE=$(AVNI_AWS_PROFILE) ansible -i $(LOADTEST_INV) all -m ping

## Publish a built jar so deploys stop depending on who has one locally.
## Usage: make loadtest-publish-server VERSION=1.5.0 JAR=/path/to/avni-server.jar
loadtest-publish-server: check-loadtest-version check-loadtest-profile
ifndef JAR
	$(error JAR is undefined. Point it at the built avni-server jar.)
endif
	aws s3 cp $(JAR) s3://$(LOADTEST_BUCKET)/deployables/avni-server-$(VERSION).jar \
	  --profile $(AVNI_AWS_PROFILE)

loadtest-publish-etl: check-loadtest-version check-loadtest-profile
ifndef JAR
	$(error JAR is undefined. Point it at the built avni-etl jar.)
endif
	aws s3 cp $(JAR) s3://$(LOADTEST_BUCKET)/deployables/avni-etl-$(VERSION).jar \
	  --profile $(AVNI_AWS_PROFILE)

# Fetch a published jar into a scratch directory the deploy roles can read.
# The roles copy from the control machine, so the artefact has to land locally
# first; this is the step that otherwise becomes "ask someone for the jar".
loadtest-fetch-%: check-loadtest-version check-loadtest-profile
	@mkdir -p $(LOADTEST_WORK)
	aws s3 cp s3://$(LOADTEST_BUCKET)/deployables/avni-$*-$(VERSION).jar \
	  $(LOADTEST_WORK)/avni-$*.jar --profile $(AVNI_AWS_PROFILE)

## Full configure: base, security, jdk, newrelic, webapp, server.
## LIMIT=<instance id> configures one host, e.g. a copy app_instance_count just added.
loadtest-configure-server: check-loadtest-version check-loadtest-outputs loadtest-fetch-server
	APPLICATION_ZIP_PATH=$(LOADTEST_WORK)/ APPLICATION_ZIP_FILE_NAME=avni-server.jar \
	$(LOADTEST_ANSIBLE_ENV) AVNI_AWS_PROFILE=$(AVNI_AWS_PROFILE) \
	ansible-playbook loadtest_avni_servers.yml -i $(LOADTEST_INV) \
	  $(if $(LIMIT),--limit $(LIMIT)) \
	  $(LOADTEST_VAULT_ARG) \
	  --extra-vars @$(LOADTEST_VARS_JSON) \
	  --extra-vars '{$(LOADTEST_COMMON_VARS),"application_user":"avni-server-user"}'

## Deploy only: stop, replace the jar, start.
loadtest-deploy-server: check-loadtest-version check-loadtest-outputs loadtest-fetch-server
	APPLICATION_ZIP_PATH=$(LOADTEST_WORK)/ APPLICATION_ZIP_FILE_NAME=avni-server.jar \
	$(LOADTEST_ANSIBLE_ENV) AVNI_AWS_PROFILE=$(AVNI_AWS_PROFILE) \
	ansible-playbook deploy_app_to_servers.yml -i $(LOADTEST_INV) \
	  $(LOADTEST_VAULT_ARG) \
	  --extra-vars '{$(LOADTEST_COMMON_VARS),"deploy_app_name":"avni","deploy_app_hosts":"avniservers","deploy_app_remote_user":"avni-server-user","deploy_app_env":"loadtest","deploy_app_role":"avni_appserver","deploy_app_env_vars_file":"group_vars/loadtest_vars.yml","deploy_app_env_secret_vars_file":"group_vars/loadtest_vars.yml"}' \
	  --extra-vars @$(LOADTEST_VARS_JSON)

loadtest-configure-etl: check-loadtest-version check-loadtest-outputs loadtest-fetch-etl
	APPLICATION_ZIP_PATH=$(LOADTEST_WORK)/ APPLICATION_ZIP_FILE_NAME=avni-etl.jar \
	$(LOADTEST_ANSIBLE_ENV) AVNI_AWS_PROFILE=$(AVNI_AWS_PROFILE) \
	ansible-playbook loadtest_etl_servers.yml -i $(LOADTEST_INV) \
	  $(LOADTEST_VAULT_ARG) \
	  --extra-vars @$(LOADTEST_VARS_JSON) \
	  --extra-vars '{"install_jdk":"true","java_apt_package":"openjdk-17-jdk"}'

# =============================================================================
# VAPT environment (../provision/tofu/envs/vapt)
#
# A public, production-like copy in the load-test account for an outside security test, torn
# down afterwards. Same machinery as load-test -- dynamic inventory, Instance Connect tunnel,
# secrets fetched before Ansible starts -- with production's builds:
#
#   avni-server 5e471f433 (18.3)   avni-webapp 30cf3fcf9 (v18.3.0)   avni-etl 2c9bbd13c (v18.3.0)
#
# the commits of the last successful PROD_deploy / PRODUCTION_deploy on CircleCI. Their CircleCI
# artefacts are copied into the environment's bucket (vapt-publish) so a redeploy does not depend
# on CircleCI's artefact retention.
#
# Credentials in the environment, from the Identity Center profile:
#   eval "$(aws configure export-credentials --profile avni-load-test-sso --format env)"
#
# First deploy, in order:
#   make vapt-publish            copy production's builds into the bucket (once)
#   make vapt-db-bootstrap       extensions, roles, reporting databases   <- run by a person
#   make vapt-configure-server   Flyway builds the schema on first start
#   make vapt-db-bootstrap       again: grants on the migrated tables     <- run by a person
#   make vapt-configure-etl
#   make vapt-configure-reporting
# =============================================================================

VAPT_ACCOUNT     := 936573213727
VAPT_TF_DIR      ?= ../provision/tofu/envs/vapt
VAPT_INV         := inventory/vapt/aws_ec2.yml
VAPT_WORK        := /tmp/avni-vapt-deployables
VAPT_VARS_JSON    = $(VAPT_WORK)/extra-vars.json
VAPT_BUCKET      := s3://avni-vapt-$(VAPT_ACCOUNT)/deployables
VAPT_SERVER_BUILD ?= 5e471f433
VAPT_WEBAPP_BUILD ?= 30cf3fcf9
VAPT_ETL_BUILD    ?= 2c9bbd13c
# CircleCI artefacts of those builds (build jobs 28136, 23980 and 4642).
VAPT_SERVER_URL  := https://output.circle-artifacts.com/output/job/e746eeaf-3e9a-4c9b-bbf8-67e6421eb604/artifacts/0/~/artifacts/avni-server-0.0.1-SNAPSHOT.jar
VAPT_WEBAPP_URL  := https://output.circle-artifacts.com/output/job/5e6060f6-b92e-4f0d-9c4e-97d702f674b9/artifacts/0/~/artifacts/avni-webapp.tgz
VAPT_ETL_URL     := https://output.circle-artifacts.com/output/job/17564b62-67ba-4c04-9c1f-ed84b6570300/artifacts/0/~/artifacts/avni-etl.jar
VAPT_ANSIBLE_ENV := OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES

check-vapt-creds:
	@test -n "$$AWS_ACCESS_KEY_ID" || \
	  (echo "No AWS credentials in the environment."; \
	   echo '  eval "$$(aws configure export-credentials --profile avni-load-test-sso --format env)"'; exit 1)
	@acct=$$(aws sts get-caller-identity --query Account --output text 2>/dev/null); \
	 test "$$acct" = "$(VAPT_ACCOUNT)" || \
	  (echo "Credentials are for account '$$acct', not the load-test account $(VAPT_ACCOUNT)."; exit 1)

# Secrets and OpenTofu outputs, written to a file only this user can read.
vapt-vars: check-vapt-creds
	@mkdir -p $(VAPT_WORK)
	@# A temporary file per run, so two targets started together cannot take each other's.
	@umask 077; tmp=$$(mktemp $(VAPT_WORK)/extra-vars.XXXXXX); \
	  AVNI_TOFU_DIR=$(VAPT_TF_DIR) AVNI_WORK=$(VAPT_WORK) python3 scripts/vapt-extra-vars.py > $$tmp \
	  && mv $$tmp $(VAPT_VARS_JSON) || { rm -f $$tmp; exit 1; }

vapt-hosts: check-vapt-creds
	@$(VAPT_ANSIBLE_ENV) ansible-inventory -i $(VAPT_INV) --graph

vapt-ping: check-vapt-creds
	@$(VAPT_ANSIBLE_ENV) ansible -i $(VAPT_INV) all -m ping

## Pause and resume between test windows: the three hosts and the database, nothing destroyed.
## Credentials already in the environment are used; otherwise the profile below, which anyone
## else overrides with their own: make vapt-start VAPT_PROFILE=<their profile>.
## A database left stopped is restarted by AWS after seven days and stopped again automatically
## (enable_db_autostop in envs/vapt). vapt-start waits until the database accepts connections;
## the load-test warm-up does not apply here and is skipped.
VAPT_PROFILE     ?= avni-load-test-sso
VAPT_ENV_CTL      = AVNI_AWS_PROFILE=$(VAPT_PROFILE) AVNI_ENVIRONMENT=vapt AVNI_DB_INSTANCE=avni-vapt \
                    AVNI_WARMUP=no bash ../provision/scripts/env-teardown.sh

vapt-start:
	@$(VAPT_ENV_CTL) start

vapt-stop:
	@$(VAPT_ENV_CTL) stop

vapt-status:
	@$(VAPT_ENV_CTL) status

## Copy production's builds from CircleCI into the environment's bucket. Once.
vapt-publish: check-vapt-creds
	@mkdir -p $(VAPT_WORK)
	curl -sfL -o $(VAPT_WORK)/avni-server.jar '$(VAPT_SERVER_URL)'
	curl -sfL -o $(VAPT_WORK)/avni-webapp.tgz '$(VAPT_WEBAPP_URL)'
	curl -sfL -o $(VAPT_WORK)/avni-etl.jar '$(VAPT_ETL_URL)'
	aws s3 cp $(VAPT_WORK)/avni-server.jar $(VAPT_BUCKET)/avni-server-$(VAPT_SERVER_BUILD).jar
	aws s3 cp $(VAPT_WORK)/avni-webapp.tgz $(VAPT_BUCKET)/avni-webapp-$(VAPT_WEBAPP_BUILD).tgz
	aws s3 cp $(VAPT_WORK)/avni-etl.jar $(VAPT_BUCKET)/avni-etl-$(VAPT_ETL_BUILD).jar

vapt-fetch: check-vapt-creds
	@mkdir -p $(VAPT_WORK)
	aws s3 cp --only-show-errors $(VAPT_BUCKET)/avni-server-$(VAPT_SERVER_BUILD).jar $(VAPT_WORK)/avni-server.jar
	aws s3 cp --only-show-errors $(VAPT_BUCKET)/avni-webapp-$(VAPT_WEBAPP_BUILD).tgz $(VAPT_WORK)/avni-webapp.tgz
	aws s3 cp --only-show-errors $(VAPT_BUCKET)/avni-etl-$(VAPT_ETL_BUILD).jar $(VAPT_WORK)/avni-etl.jar

## Extensions, roles and the reporting databases, through a tunnel via the app host.
## Run by a person, before the first server start and again after it.
vapt-db-bootstrap: vapt-vars
	@set -a; eval "$$(python3 -c 'import json,shlex;d=json.load(open("$(VAPT_VARS_JSON)"));print("VAPT_METABASE_DB_PASSWORD="+shlex.quote(d["vapt_metabase_db_password"]));print("VAPT_SUPERSET_DB_PASSWORD="+shlex.quote(d["vapt_superset_db_password"]))')"; set +a; \
	AVNI_ENVIRONMENT=vapt AVNI_TOFU_DIR=$(abspath $(VAPT_TF_DIR)) \
	AVNI_DB_SQL=$(abspath ../provision/scripts/vapt-db-bootstrap.sql) AVNI_DB_LOCAL_PORT=15433 \
	bash ../provision/scripts/db-bootstrap.sh

## avni-server with avni-webapp.
vapt-configure-server: vapt-vars vapt-fetch
	APPLICATION_ZIP_PATH=$(VAPT_WORK)/ APPLICATION_ZIP_FILE_NAME=avni-server.jar \
	WEBAPP_ZIP_PATH=$(VAPT_WORK)/ WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz \
	$(VAPT_ANSIBLE_ENV) ansible-playbook vapt_avni_servers.yml -i $(VAPT_INV) \
	  --extra-vars @$(VAPT_VARS_JSON) \
	  --extra-vars '{"install_jdk":true,"java_apt_package":"openjdk-21-jdk","application_user":"avni-server-user"}' \
	  $(EXTRA_ARGS)

vapt-configure-etl: vapt-vars vapt-fetch
	APPLICATION_ZIP_PATH=$(VAPT_WORK)/ APPLICATION_ZIP_FILE_NAME=avni-etl.jar \
	$(VAPT_ANSIBLE_ENV) ansible-playbook vapt_etl_servers.yml -i $(VAPT_INV) \
	  --extra-vars @$(VAPT_VARS_JSON) \
	  --extra-vars '{"install_jdk":true,"java_apt_package":"openjdk-17-jdk"}' \
	  $(EXTRA_ARGS)

## Metabase, Tanuh Superset and tanuh-webapp. Superset needs production's ECR repository policy
## to admit this account. metabase_db_trigger is skipped, as on production's first run: the table
## it guards exists only once Metabase has started.
vapt-configure-reporting: vapt-vars
	$(VAPT_ANSIBLE_ENV) ansible-playbook vapt_reporting_servers.yml -i $(VAPT_INV) \
	  --extra-vars @$(VAPT_VARS_JSON) --skip-tags metabase_db_trigger \
	  $(EXTRA_ARGS)

# =============================================================================
# tanuhsamvit: Tanuh's dedicated Avni (provision/tofu/envs/tanuhsamvit) in account
# tanuh-dedicated-saas (458149162631), at https://tanuhsamvit.avniproject.org.
#
# Production's builds of all six artefacts. Each build is a commit plus the CircleCI artefact URL
# of its build job; tanuhsamvit-publish copies the artefacts into the environment's bucket, so a
# redeploy does not depend on CircleCI's artefact retention. No build is pinned here: pass them on
# the command line, or set them in a local, uncommitted configure/tanuhsamvit.mk, e.g.
#   TSV_SERVER_BUILD := <commit>
#   TSV_SERVER_URL   := https://output.circle-artifacts.com/.../avni-server-0.0.1-SNAPSHOT.jar
# and likewise TSV_WEBAPP_*, TSV_ETL_*, TSV_RULES_* (rules-server.tgz), TSV_INT_* (the
# integration jar) and TSV_INT_WEBAPP_* (avni-int-admin-app.tgz). The admin app is optional:
# CircleCI compiles each environment's integration address into its build, so none of its
# builds fits tanuhsamvit; with TSV_INT_WEBAPP_* unset it is neither published nor installed.
#
# Credentials in the environment, from the Identity Center profile:
#   eval "$(aws configure export-credentials --profile tanuh-dedicated-saas --format env)"
#
# First deploy, in order (docs/tanuhsamvit.md has the whole runbook):
#   make tanuhsamvit-publish                copy production's builds into the bucket
#   make tanuhsamvit-db-bootstrap           extensions, roles, avni_int, superset  <- run by a person
#   make tanuhsamvit-configure-server       Flyway builds the schema on first start
#   make tanuhsamvit-db-bootstrap           again: grants on the migrated tables   <- run by a person
#   make tanuhsamvit-upload-user            the rules server's login               <- run by a person
#   make tanuhsamvit-configure-rules
#   make tanuhsamvit-configure-etl
#   make tanuhsamvit-configure-integration
#   make tanuhsamvit-configure-reporting
#   make tanuhsamvit-configure-webapp       the physician webapp, on the app host
# =============================================================================
-include tanuhsamvit.mk

TSV_ACCOUNT      := 458149162631
TSV_TF_DIR       ?= ../provision/tofu/envs/tanuhsamvit
TSV_INV          := inventory/tanuhsamvit/aws_ec2.yml
TSV_WORK         := /tmp/avni-tanuhsamvit-deployables
TSV_VARS_JSON     = $(TSV_WORK)/extra-vars.json
TSV_BUCKET       := s3://avni-tanuhsamvit-$(TSV_ACCOUNT)/deployables
TSV_ANSIBLE_ENV  := OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES
TSV_INT_JAR      := integrator-0.0.2-SNAPSHOT.jar
TSV_ALL_BUILDS   := TSV_SERVER_BUILD TSV_SERVER_URL TSV_WEBAPP_BUILD TSV_WEBAPP_URL \
                    TSV_ETL_BUILD TSV_ETL_URL TSV_RULES_BUILD TSV_RULES_URL \
                    TSV_INT_BUILD TSV_INT_URL

check-tanuhsamvit-creds:
	@test -n "$$AWS_ACCESS_KEY_ID" || \
	  (echo "No AWS credentials in the environment."; \
	   echo '  eval "$$(aws configure export-credentials --profile tanuh-dedicated-saas --format env)"'; exit 1)
	@acct=$$(aws sts get-caller-identity --query Account --output text 2>/dev/null); \
	 test "$$acct" = "$(TSV_ACCOUNT)" || \
	  (echo "Credentials are for account '$$acct', not tanuh-dedicated-saas $(TSV_ACCOUNT)."; exit 1)

# Stops a target whose builds are not set, naming them: $(call tsv-need,<variable names>)
tsv-need = $(if $(strip $(foreach v,$(1),$(if $($(v)),,$(v)))),$(error Not set: $(strip $(foreach v,$(1),$(if $($(v)),,$(v)))) -- see the tanuhsamvit section of the Makefile))

# Copies one published build into the work directory: $(call tsv-fetch,<name in bucket>,<local name>)
tsv-fetch = mkdir -p $(TSV_WORK) && aws s3 cp --only-show-errors $(TSV_BUCKET)/$(1) $(TSV_WORK)/$(2)

# Secrets and OpenTofu outputs, written to a file only this user can read.
tanuhsamvit-vars: check-tanuhsamvit-creds
	@mkdir -p $(TSV_WORK)
	@umask 077; tmp=$$(mktemp $(TSV_WORK)/extra-vars.XXXXXX); \
	  AVNI_TOFU_DIR=$(TSV_TF_DIR) AVNI_WORK=$(TSV_WORK) python3 scripts/tanuhsamvit-extra-vars.py > $$tmp \
	  && mv $$tmp $(TSV_VARS_JSON) || { rm -f $$tmp; exit 1; }

tanuhsamvit-hosts: check-tanuhsamvit-creds
	@$(TSV_ANSIBLE_ENV) ansible-inventory -i $(TSV_INV) --graph

tanuhsamvit-ping: check-tanuhsamvit-creds
	@$(TSV_ANSIBLE_ENV) ansible -i $(TSV_INV) all -m ping

## Copy production's builds from CircleCI into the environment's bucket, named by commit.
tanuhsamvit-publish: check-tanuhsamvit-creds
	$(call tsv-need,$(TSV_ALL_BUILDS))
	@mkdir -p $(TSV_WORK)/publish
	curl -sfL -o $(TSV_WORK)/publish/avni-server.jar '$(TSV_SERVER_URL)'
	curl -sfL -o $(TSV_WORK)/publish/avni-webapp.tgz '$(TSV_WEBAPP_URL)'
	curl -sfL -o $(TSV_WORK)/publish/avni-etl.jar '$(TSV_ETL_URL)'
	curl -sfL -o $(TSV_WORK)/publish/rules-server.tgz '$(TSV_RULES_URL)'
	curl -sfL -o $(TSV_WORK)/publish/integration.jar '$(TSV_INT_URL)'
	aws s3 cp $(TSV_WORK)/publish/avni-server.jar $(TSV_BUCKET)/avni-server-$(TSV_SERVER_BUILD).jar
	aws s3 cp $(TSV_WORK)/publish/avni-webapp.tgz $(TSV_BUCKET)/avni-webapp-$(TSV_WEBAPP_BUILD).tgz
	aws s3 cp $(TSV_WORK)/publish/avni-etl.jar $(TSV_BUCKET)/avni-etl-$(TSV_ETL_BUILD).jar
	aws s3 cp $(TSV_WORK)/publish/rules-server.tgz $(TSV_BUCKET)/rules-server-$(TSV_RULES_BUILD).tgz
	aws s3 cp $(TSV_WORK)/publish/integration.jar $(TSV_BUCKET)/integration-$(TSV_INT_BUILD).jar
ifneq ($(TSV_INT_WEBAPP_BUILD),)
	$(call tsv-need,TSV_INT_WEBAPP_URL)
	curl -sfL -o $(TSV_WORK)/publish/avni-int-admin-app.tgz '$(TSV_INT_WEBAPP_URL)'
	aws s3 cp $(TSV_WORK)/publish/avni-int-admin-app.tgz $(TSV_BUCKET)/avni-int-admin-app-$(TSV_INT_WEBAPP_BUILD).tgz
endif

## Run by a person: it connects to the database (docs/tanuhsamvit.md).
tanuhsamvit-db-bootstrap: tanuhsamvit-vars
	@set -a; eval "$$(python3 -c 'import json,shlex;d=json.load(open("$(TSV_VARS_JSON)"));print("TSV_INTEGRATION_DB_PASSWORD="+shlex.quote(d["tsv_integration_db_password"]));print("TSV_SUPERSET_DB_PASSWORD="+shlex.quote(d["tsv_superset_db_password"]))')"; set +a; \
	AVNI_ENVIRONMENT=tanuhsamvit AVNI_TOFU_DIR=$(abspath $(TSV_TF_DIR)) \
	AVNI_DB_SQL=$(abspath ../provision/scripts/tanuhsamvit-db-bootstrap.sql) AVNI_DB_LOCAL_PORT=15434 \
	bash ../provision/scripts/db-bootstrap.sh

## Run by a person: it connects to the database. After the first configure-server, before
## configure-rules (docs/tanuhsamvit.md).
tanuhsamvit-upload-user: tanuhsamvit-vars
	AVNI_ENVIRONMENT=tanuhsamvit AVNI_TOFU_DIR=$(abspath $(TSV_TF_DIR)) AVNI_SSM_PREFIX=/avni/tanuhsamvit \
	AVNI_DB_LOCAL_PORT=15434 bash ../provision/scripts/upload-user.sh

tanuhsamvit-configure-server: tanuhsamvit-vars
	$(call tsv-need,TSV_SERVER_BUILD TSV_WEBAPP_BUILD)
	$(call tsv-fetch,avni-server-$(TSV_SERVER_BUILD).jar,avni-server.jar)
	$(call tsv-fetch,avni-webapp-$(TSV_WEBAPP_BUILD).tgz,avni-webapp.tgz)
	APPLICATION_ZIP_PATH=$(TSV_WORK)/ APPLICATION_ZIP_FILE_NAME=avni-server.jar \
	WEBAPP_ZIP_PATH=$(TSV_WORK)/ WEBAPP_ZIP_FILE_NAME=avni-webapp.tgz \
	$(TSV_ANSIBLE_ENV) ansible-playbook tanuhsamvit_avni_servers.yml -i $(TSV_INV) \
	  --extra-vars @$(TSV_VARS_JSON) \
	  --extra-vars '{"install_jdk":true,"java_apt_package":"openjdk-21-jdk","application_user":"avni-server-user"}' \
	  $(EXTRA_ARGS)

## Node 10 through nvm, as production (roles/rules_server). Its own playbook: see tanuhsamvit_rules_server.yml.
tanuhsamvit-configure-rules: tanuhsamvit-vars
	$(call tsv-need,TSV_RULES_BUILD)
	$(call tsv-fetch,rules-server-$(TSV_RULES_BUILD).tgz,rules-server.tgz)
	APPLICATION_ZIP_PATH=$(TSV_WORK)/ APPLICATION_ZIP_FILE_NAME=rules-server.tgz \
	$(TSV_ANSIBLE_ENV) ansible-playbook tanuhsamvit_rules_server.yml -i $(TSV_INV) \
	  --extra-vars @$(TSV_VARS_JSON) \
	  $(EXTRA_ARGS)

tanuhsamvit-configure-etl: tanuhsamvit-vars
	$(call tsv-need,TSV_ETL_BUILD)
	$(call tsv-fetch,avni-etl-$(TSV_ETL_BUILD).jar,avni-etl.jar)
	APPLICATION_ZIP_PATH=$(TSV_WORK)/ APPLICATION_ZIP_FILE_NAME=avni-etl.jar \
	$(TSV_ANSIBLE_ENV) ansible-playbook tanuhsamvit_etl_servers.yml -i $(TSV_INV) \
	  --extra-vars @$(TSV_VARS_JSON) \
	  --extra-vars '{"install_jdk":true,"java_apt_package":"openjdk-17-jdk"}' \
	  $(EXTRA_ARGS)

## Java 17: integration-service/build.gradle builds for it.
tanuhsamvit-configure-integration: tanuhsamvit-vars
	$(call tsv-need,TSV_INT_BUILD)
	$(call tsv-fetch,integration-$(TSV_INT_BUILD).jar,$(TSV_INT_JAR))
	$(if $(TSV_INT_WEBAPP_BUILD),$(call tsv-fetch,avni-int-admin-app-$(TSV_INT_WEBAPP_BUILD).tgz,avni-int-admin-app.tgz))
	APPLICATION_ZIP_PATH=$(TSV_WORK)/ APPLICATION_ZIP_FILE_NAME=$(TSV_INT_JAR) \
	$(if $(TSV_INT_WEBAPP_BUILD),WEBAPP_ZIP_PATH=$(TSV_WORK)/ WEBAPP_ZIP_FILE_NAME=avni-int-admin-app.tgz) \
	$(TSV_ANSIBLE_ENV) ansible-playbook tanuhsamvit_integration_servers.yml -i $(TSV_INV) \
	  --extra-vars @$(TSV_VARS_JSON) \
	  --extra-vars '{"install_jdk":true,"java_apt_package":"openjdk-17-jdk"}' \
	  $(EXTRA_ARGS)

## Tanuh's physician webapp on the app host. Built there from the tanuh-webapp repository at the
## release in group_vars/tanuhsamvit_vars.yml (tanuh_webapp_git_ref), so it needs no publish step.
tanuhsamvit-configure-webapp: tanuhsamvit-vars
	$(TSV_ANSIBLE_ENV) ansible-playbook tanuhsamvit_physician_webapp.yml -i $(TSV_INV) \
	  --extra-vars @$(TSV_VARS_JSON) \
	  $(EXTRA_ARGS)

tanuhsamvit-configure-reporting: tanuhsamvit-vars
	$(TSV_ANSIBLE_ENV) ansible-playbook tanuhsamvit_reporting_servers.yml -i $(TSV_INV) \
	  --extra-vars @$(TSV_VARS_JSON) \
	  $(EXTRA_ARGS)
