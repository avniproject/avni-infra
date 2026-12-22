# The link to Tanuh's databases

A private, one-way connection from one of Avni's VPCs to a database in a Tanuh AWS account, without the public internet. The first use is the SAMVIT feed: Avni's prod ETL host writes reporting data, with personal details removed, into the SAMVIT programme dashboard's staging database in `tanuh-staging` (234432913930).

Tanuh's side is in code: [`tanuh-samanvay-infra/docs/avni-link.md`](https://github.com/TANUH-AI/tanuh-samanvay-infra/blob/main/docs/avni-link.md) has the design, the checks and who can change what. **Avni's side is made by hand**, like the rest of this account: these are the steps, and the table at the end records what exists.

## What Avni's side is

For each Tanuh database, in the one Avni VPC that needs it:

- a **resource endpoint**, which makes the database's own RDS hostname resolve, inside that VPC, to private addresses in the VPC's subnets;
- a **security group** on the endpoint that lets in the one host that uses it, on the database's port, and nothing else.

Connections can only start from Avni's side. Tanuh cannot reach this account through the link.

**Every endpoint goes in Avni's prod VPC.** Tanuh's organisations are all on Avni's prod environment, the ones whose data goes to Tanuh's staging as well as those for Tanuh's prod, so the feed runs there. Tanuh staging's databases and, later, Tanuh prod's both get their endpoints in the prod VPC, and no other Avni VPC gets one. From a VPC without an endpoint, the hostname resolves to an address in Tanuh's VPC that nothing routes to.

Inside the prod VPC, only the logins keep Tanuh's staging and prod data apart: the feed for each organisation is given the logins of the one Tanuh database its data goes to.

**One exception, in the staging VPC.** [avni-data-feed](https://github.com/avniproject/avni-data-feed) is tried out on Avni's staging before prod (avniproject/avni-data-feed#7): its staging host (`staging data-feed`, [data-feed-host.md](data-feed-host.md)) copies Avni staging's test organisation `tanuh_uat1` into Tanuh staging's dashboard database, in the dataset `tanuh_uat1` of tenant `tanuh_uat`. For that, Tanuh staging's `samvit-dashboard-staging` also has an endpoint in Avni's staging VPC, whose security group lets in that host only. Tanuh prod's databases never get one there. Making it is [The staging data-feed endpoint](#the-staging-data-feed-endpoint).

**These are changes to Avni's prod VPC**, and step 7 may change the prod ETL host's security group. Make them as you would any other prod change. The staging exception changes only the staging VPC.

## Adding an endpoint

You need AWS CLI v2, recent enough to know `--vpc-endpoint-type Resource`: if `aws ec2 create-vpc-endpoint help` does not list `--resource-configuration-arn`, update the CLI. You need an `AvniOpsAdmin` session (`aws sso login --sso-session samanvay`, profile `avni-admin`), and from Tanuh's admin, the outputs of their apply: `resource_share_arn`, `availability_zone_ids`, and for the database, `resource_configuration_arn`, `hostname` and `port`.

```bash
export AWS_PROFILE=avni-admin
SHARE=<resource_share_arn>
CONFIG=<resource_configuration_arn>
PORT=5432
NAME=tanuh-link-staging-samvit-dashboard   # tanuh-link-<Tanuh env>-<database name>
```

1. **Accept the share.** Tanuh shares with this account, not with a VPC.

   ```bash
   aws ram get-resource-share-invitations \
     --query "resourceShareInvitations[?resourceShareArn=='$SHARE'].[resourceShareInvitationArn,status]"
   aws ram accept-resource-share-invitation --resource-share-invitation-arn <invitation arn>
   ```

   No invitation means RAM's sharing with the Organization is on and the share arrived without one. Either way, `aws ram list-resources --resource-owner OTHER-ACCOUNTS` then lists the configuration.

2. **Find the prod VPC and the prod ETL host:**

   ```bash
   aws ec2 describe-instances --filters Name=instance-state-name,Values=running \
     --query 'Reservations[].Instances[].[Tags[?Key==`Name`]|[0].Value,InstanceId,VpcId,SecurityGroups[].GroupId]' \
     --output text
   VPC=<the prod VPC's ID>
   ETL_IP=<the prod ETL host's private IP>
   ```

   The prod ETL host is `prod integration`. Its security groups are shared with other hosts (`server-sg` with `Prod machine`), so the endpoint lets the host in by its private IP, not by a group. If the host is replaced and its IP changes, change the endpoint's rule to match.

3. **Pick two private subnets, in different zones.** An endpoint takes at most one subnet in each zone, and at least one of the two must be in one of `availability_zone_ids`. Zone names differ between accounts, so match zone IDs:

   ```bash
   aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC \
     --query 'Subnets[].[SubnetId,AvailabilityZoneId,MapPublicIpOnLaunch,Tags[?Key==`Name`]|[0].Value]' --output text
   SUBNET_A=<subnet>
   SUBNET_B=<subnet in another zone>
   ```

4. **Check the VPC resolves private names.** Both must be `true`; the endpoint's DNS needs them.

   ```bash
   aws ec2 describe-vpc-attribute --vpc-id $VPC --attribute enableDnsSupport
   aws ec2 describe-vpc-attribute --vpc-id $VPC --attribute enableDnsHostnames
   ```

   If `enableDnsHostnames` is `false`, turning it on (`aws ec2 modify-vpc-attribute --vpc-id $VPC --enable-dns-hostnames`) gives instances with public addresses public DNS names and changes nothing else.

5. **Make the endpoint's security group**, letting in the ETL host only:

   ```bash
   SG=$(aws ec2 create-security-group --vpc-id $VPC --group-name $NAME \
     --description "The link to Tanuh: in from the ETL host only. avni-infra docs/tanuh-link.md" \
     --query GroupId --output text)
   aws ec2 authorize-security-group-ingress --group-id $SG \
     --ip-permissions "IpProtocol=tcp,FromPort=$PORT,ToPort=$PORT,IpRanges=[{CidrIp=$ETL_IP/32,Description=prod integration (ETL)}]"
   aws ec2 revoke-security-group-egress --group-id $SG \
     --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]'
   ```

6. **Make the endpoint:**

   ```bash
   aws ec2 create-vpc-endpoint --vpc-endpoint-type Resource --vpc-id $VPC \
     --subnet-ids $SUBNET_A $SUBNET_B --security-group-ids $SG \
     --resource-configuration-arn $CONFIG --private-dns-enabled \
     --tag-specifications "ResourceType=vpc-endpoint,Tags=[{Key=Name,Value=$NAME},{Key=ManagedBy,Value=hand: avni-infra docs/tanuh-link.md}]"
   ```

   Wait until `aws ec2 describe-vpc-endpoints --filters Name=tag:Name,Values=$NAME --query 'VpcEndpoints[0].State'` says `available`.

   The first endpoint, in December 2026, needed nothing more: the default private DNS setting covered the RDS hostname, and AWS made a private hosted zone for it on the VPC.

   Then, on the ETL host, `getent hosts <hostname>` must give private addresses in this VPC's subnets. If it gives an address in Tanuh's range instead, private DNS did not cover the RDS hostname: delete the endpoint and make it again with the hostname named, adding this to the command above:

   ```bash
     --dns-options "PrivateDnsPreference=SPECIFIED_DOMAINS_ONLY,PrivateDnsSpecifiedDomains=<hostname>"
   ```

7. **Let the ETL host out to it**, if one of its security groups limits what it sends. Skip this when any of them allows all outbound traffic, as all of `prod integration`'s do:

   ```bash
   aws ec2 authorize-security-group-egress --group-id <the ETL host's security group> \
     --ip-permissions "IpProtocol=tcp,FromPort=$PORT,ToPort=$PORT,UserIdGroupPairs=[{GroupId=$SG}]"
   ```

8. **Run the checks** in Tanuh's doc, [Checking it](https://github.com/TANUH-AI/tanuh-samanvay-infra/blob/main/docs/avni-link.md#checking-it), on the ETL host, including the one from a host the endpoint does not let in (`staging integration`, in the staging VPC: since the staging data-feed endpoint, the hostname resolves there to that endpoint, whose security group turns `staging integration` away, so the check still gives `closed`). The hosts run the SSM agent, so `aws ssm send-command --document-name AWS-RunShellScript` runs them without a login.

9. **Record what you made** in the table below, in a pull request on this repository.

## The staging data-feed endpoint

The steps above, with these values. The share is already accepted (step 1), and the resource configuration is the one the prod endpoint uses.

```bash
export AWS_PROFILE=avni-admin
CONFIG=arn:aws:vpc-lattice:ap-south-1:234432913930:resourceconfiguration/rcfg-05c31aaa685f1e71b
HOST=samvit-dashboard-staging.c9mw62k2ap6f.ap-south-1.rds.amazonaws.com
PORT=5432
NAME=tanuh-link-staging-samvit-dashboard-avni-staging   # tanuh-link-<Tanuh env>-<database name>-avni-staging
VPC=vpc-04cd7e2031b435de1                                # staging
SUBNET_A=subnet-030db665bbbc1d12a                        # staging Subnet A, aps1-az1
SUBNET_B=subnet-052760da3eb9af333                        # staging Subnet B, aps1-az3
FEED_SG=sg-021a60b094b16887b                             # staging-data-feed, on the data-feed host only
```

The subnets are in the same zones as the prod endpoint's, so they match the gateway's `availability_zone_ids`. Both of the VPC's DNS attributes are `true`, and it has no private hosted zone of its own (`aws route53 list-hosted-zones-by-vpc --vpc-id $VPC --vpc-region ap-south-1` lists none), so nothing else answers for the hostname.

1. **The endpoint's security group**, letting in the data-feed host by its own group. `staging-data-feed` is on that host and nothing else, so the rule names the group, and it holds if the host is replaced.

   ```bash
   SG=$(aws ec2 create-security-group --vpc-id $VPC --group-name $NAME \
     --description "The link to Tanuh: in from the staging data-feed host only. avni-infra docs/tanuh-link.md" \
     --query GroupId --output text)
   aws ec2 authorize-security-group-ingress --group-id $SG \
     --ip-permissions "IpProtocol=tcp,FromPort=$PORT,ToPort=$PORT,UserIdGroupPairs=[{GroupId=$FEED_SG,Description=staging data-feed}]"
   aws ec2 revoke-security-group-egress --group-id $SG \
     --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]'
   ```

2. **The endpoint**, as step 6. Its private DNS makes the Tanuh database's hostname resolve, in the staging VPC only, to the endpoint's addresses in the two subnets: AWS makes a private hosted zone for the hostname and attaches it to the VPC, as it did for the prod endpoint. There is no DNS record to add by hand.

   ```bash
   aws ec2 create-vpc-endpoint --vpc-endpoint-type Resource --vpc-id $VPC \
     --subnet-ids $SUBNET_A $SUBNET_B --security-group-ids $SG \
     --resource-configuration-arn $CONFIG --private-dns-enabled \
     --tag-specifications "ResourceType=vpc-endpoint,Tags=[{Key=Name,Value=$NAME},{Key=ManagedBy,Value=hand: avni-infra docs/tanuh-link.md}]"
   aws ec2 describe-vpc-endpoints --filters Name=tag:Name,Values=$NAME --query 'VpcEndpoints[0].State'   # until Available
   aws route53 list-hosted-zones-by-vpc --vpc-id $VPC --vpc-region ap-south-1 --query 'HostedZoneSummaries[].Name'   # the hostname
   ```

3. **The data-feed host needs no change.** `staging-data-feed` already lets the host out on 5432 to `10.20.0.0/16`, which holds the endpoint's addresses.

4. **Check it** on the data-feed host (`ssh avni-data-feed-staging`, or `aws ssm send-command` to `i-01b6b633d30243652`), with Tanuh's [Checking it](https://github.com/TANUH-AI/tanuh-samanvay-infra/blob/main/docs/avni-link.md#checking-it) and `<hostname>` as `$HOST`:

   - `getent hosts $HOST` gives addresses in `10.20.1.0/24` and `10.20.2.0/24`;
   - the `openssl s_client` check gives `Verify return code: 0 (ok)`, and the `psql` checks give the expected refusals (the host has no `psql`: run them in a `postgres:16` container, `docker run --rm --network host postgres:16 psql …`);
   - from `staging integration`, in the same VPC, the `/dev/tcp` check gives `closed`: the endpoint's group lets in the data-feed host only.

5. **Record it** in the table below.

About USD 15 a month more, on Avni's bill. To take it away, as below; the data-feed host's group needs no change.

## Taking one away

Delete the endpoint (`aws ec2 delete-vpc-endpoints --vpc-endpoint-ids <id>`). Its network interfaces take a few minutes to go, and until they have, deleting its security group fails with `DependencyViolation`: wait until `aws ec2 describe-vpc-endpoints --vpc-endpoint-ids <id>` no longer finds it, or shows `deleted`. Then delete its security group, and the ETL host's outbound rule if step 7 added one. Take its row out of the table. Tanuh can also cut the link from their side at any time.

## Who can change it

Avni's admins (`AvniOpsAdmin`), by hand, following these steps. Tanuh's admins change Tanuh's side in `tanuh-samanvay-infra`.

## What exists

| Avni VPC | Tanuh database | Endpoint | Security group | Subnets | Made by, on |
|---|---|---|---|---|---|
| prod (`vpc-2300a74b`) | `samvit-dashboard-staging` in `tanuh-staging` | `vpce-0d6d651d5912f130c` | `sg-02ea3751acc4cc38b`, in from `prod integration` (10.100.1.136) | `subnet-7d822f15` (aps1-az1), `subnet-9e3f23d3` (aps1-az3) | Joy, 21 Dec 2026 |
| staging (`vpc-04cd7e2031b435de1`) | `samvit-dashboard-staging` in `tanuh-staging` | not yet made | in from `staging-data-feed` (`sg-021a60b094b16887b`) | `subnet-030db665bbbc1d12a` (aps1-az1), `subnet-052760da3eb9af333` (aps1-az3) | |
