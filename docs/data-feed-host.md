# Data-feed host (staging)

The host that runs [avni-data-feed](https://github.com/avniproject/avni-data-feed) on staging (avniproject/avni-data-feed#7). Every 15 minutes cron runs `/usr/local/bin/avni-data-feed-tick`, which starts the deployed image's `feed-cron` once: it runs `feed run` for each organisation's settings file in the image's `config/staging/`, one after another. With no settings files there, a tick does nothing.

The host holds no secrets. The feed's logins are in Secrets Manager under `avni-feed/staging/`, read by the container at run time through the instance role. There is no vault file for this host.

## What exists

| What | Name | Made by |
|---|---|---|
| ECR repository | `avniproject/avni-data-feed` (tags immutable, scan on push) | `reportingSystem/avni-data-feed/aws_ci_setup.sh` |
| CircleCI push role | `avni-data-feed-circleci-push`: only CircleCI project `3be52873-f6af-466b-a9dd-631a682c3d54` (avni-data-feed) may assume it; push to the one repository | `aws_ci_setup.sh` |
| Instance role and profile | `avni-data-feed-staging`: `AmazonSSMManagedInstanceCore`, ECR pull on the repository, `secretsmanager:GetSecretValue` on `avni-feed/staging/*` | `reportingSystem/avni-data-feed/aws_setup.sh` |
| Security group | `staging-data-feed` (`sg-021a60b094b16887b`): no inbound; outbound 443 and 80 to anywhere, 5432 to `10.20.0.0/16` | `aws_setup.sh` |
| EC2 instance | `staging data-feed` (`i-01b6b633d30243652`, 10.20.1.174, ap-south-1a, staging Subnet A): t3.small, Ubuntu 24.04, 20 GiB encrypted gp3, no key pair, IMDSv2 with hop limit 2 so the container reaches the instance role | `aws_setup.sh` |
| Deploy access | the instance added to `avni_circleci_instance_connect` / `avni-deploy-ssm-ssh` (`SshOverSessionManagerToDeployServers`) | `aws_setup.sh` |
| Staff access | the instance added to the SSO permission set `AvniServersNonProd` (`ShellSshAndDatabaseTunnel`, `PushOwnSshKeyFor60Seconds`), and `avni-data-feed-staging` in `configure/laptop/avni.conf` | `aws_staff_ssh.sh`, called by `aws_setup.sh` |
| Ansible | inventory group `datafeedservers` in `configure/inventory/staging` (in `ssm_proxied`), playbook `configure/staging_data_feed_servers.yml`, role `configure/roles/data_feed` | this branch |

The staging VPC has no NAT gateway, so the instance has a public address to reach ECR, Secrets Manager and Session Manager. Nothing is let in: it is reached only over Session Manager. `staging-db` (10.20.1.56) already lets in all of `10.20.0.0/16`.

The feed writes to Tanuh staging's dashboard database through a resource endpoint in the staging VPC that lets in this host only: [tanuh-link.md](tanuh-link.md#the-staging-data-feed-endpoint).

## Deploying

CircleCI's `build_image` job in avni-data-feed pushes `avniproject/avni-data-feed:<first 7 characters of the commit>` on every push to `main`; `STAGING_deploy`, after approval, runs the make target below with that tag. By hand, from `configure/`:

    AVNI_AWS_PROFILE=avni-admin make deploy-data-feed-staging image_tag=<tag>

The play pulls the tag first, so a tag that is not in ECR stops it before anything on the host changes. It then writes the tick script, `/etc/avni-data-feed/image` (the image the tick runs), the cron entry `/etc/cron.d/avni-data-feed` and log rotation, and removes all but the deployed image and the two before it. Its last tasks check the image is there, run one tick (exit 0 expected), and check a container started from the image finds itself as `assumed-role/avni-data-feed-staging/`.

To roll back, deploy an earlier tag. Settings files are part of the image, so adding an organisation is a commit to avni-data-feed and a deploy.

## Logs

People in `ops-servers-nonprod` reach the host with `ssh avni-data-feed-staging`, after re-running `configure/laptop/install.sh` to pick up the new name.

`/var/log/avni-data-feed/feed.log`, rotated daily, 30 days kept. Each line starts with a UTC time; the feed's lines are `FEED_OK`, `FEED_SKIPPED` or `FEED_FAIL` (see avni-data-feed's README). A tick that finds the previous one still running logs `FEED_SKIPPED tick: previous tick still running`.

## Taking it away

    AWS_PROFILE=avni-admin bash reportingSystem/avni-data-feed/aws_teardown.sh      # instance, security group, role, deploy and staff access
    AWS_PROFILE=avni-admin bash reportingSystem/avni-data-feed/aws_ci_teardown.sh   # ECR repository (with images) and push role

Then remove `datafeedservers` from `configure/inventory/staging` and `avni-data-feed-staging` from `configure/laptop/avni.conf`.
