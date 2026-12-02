# Laptop kit: Avni servers and databases over Session Manager

Run once: `sh configure/laptop/install.sh`. It adds your AWS sign-in profiles, makes a laptop key used only for this, routes the usual server names through Session Manager, and installs `avni-db`, `avni-logs` and `avni-vault`.

Daily:
- `ssh avni-staging`, `scp file avni-prerelease:/tmp/`, playbooks and IntelliJ SSH work under the old names. When your sign-in has lapsed, a browser tab opens.
- `avni-db up readcopy` opens the production read copy on `localhost:15432` and signs you in as yourself, no password: in IntelliJ or DBeaver choose authentication pgpass, user your work email (`docs/identity-center/db-logins.md`). `avni-db up staging prerelease` opens those on 15433 and 15434. `avni-db status`, `avni-db down`.
- For a data fix, with the matching write tile: `avni-db up prod-write` (15436), `staging-write` (15437) or `prerelease-write` (15438). Each reaches only its own primary database. How to ask for a tile: `docs/identity-center/db-write-tunnels.md`.
- `avni-vault` opens the team vault: it signs you in when needed, opens the tunnel in the background and opens https://vault.avniproject.org:8444 in the browser. The hosts line `127.0.0.1 vault.avniproject.org` is still needed once. `avni-vault status`, `avni-vault down`.
- With the AvniProdIntLogs tile: `avni-logs etl` or `avni-logs int` follows the production ETL or integration service log. No shell; Ctrl-C ends it.
- With the TanuhDeploy tile: `ssh tanuh`, and `make tanuh-webapp-prod` or `make tanuh-webapp-uat` from `configure/`. No vault password and no shared key.
- With the prod servers tile: `ssh teachnl-reporting` (TEACH Nagaland Superset).

What you can reach depends on your tiles at https://samanvay.awsapps.com/start. The staff guide "How to reach AWS: the vault, servers and deploys" has the details and screenshots.

| File | What it is |
|---|---|
| `avni.conf` | SSH config: server names to instances, through Session Manager |
| `avni-ssm-proxy.sh` | Pushes your key for 60 seconds, then opens the Session Manager SSH session |
| `avni-db` | Opens database tunnels on fixed local ports; for the read copy and the write tunnels, keeps a 15-minute sign-in token for your own login in `~/.pgpass` |
| `avni-db-person` | Admins: create, lock or list personal database logins (not installed; run from the repository) |
| `avni-logs` | Follows the production ETL or integration log |
| `avni-vault` | Opens the team vault tunnel on port 8444 and the vault in the browser |
| `install.sh` | One-time setup; `--check` reports what is missing |
