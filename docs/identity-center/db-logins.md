# Your own database login, no password

Everyone with the read copy tile has their own login on the production read copy. People given the
production write tile for a fix also have a separate write login on the production primary. Neither has a
password: you sign in to AWS with your phone code, and `avni-db` does the rest.

| Database | Command | Laptop port | Your login |
|---|---|---|---|
| Production read copy | `avni-db up readcopy` | 15432 | your work email, e.g. `asha@samanvayfoundation.org` |
| Production primary, for a fix | `avni-db up prod-write` | 15436 | your work email followed by `_write` |
| Staging, for a fix | `avni-db up staging-write` | 15437 | your work email followed by `_write` |

## Setting up IntelliJ or DBeaver, once per database

1. Run the laptop kit once more so you have the new `avni-db`: `sh configure/laptop/install.sh`.
2. `avni-db up readcopy`. A browser tab opens for your AWS sign-in when needed. The command prints the
   login it signs you in as.
3. Add a PostgreSQL connection:

   | Field | IntelliJ | DBeaver |
   |---|---|---|
   | Name | what it is: `PROD read copy`, `PROD write`, `staging write` | same |
   | Host | `localhost` | `localhost` |
   | Port | from the table above | same |
   | Authentication | **pgpass** | **PostgreSQL pgpass** |
   | User | your login from the table above; it must be filled in | same |
   | Database | `openchs` | `openchs` |

   Leave the password empty. There is none to type.
4. Make production hard to mistake:
   - IntelliJ: colour the two production connections red; untick auto-commit on `PROD write`; tick
     **Read-only** on `PROD read copy`.
   - DBeaver: connection type **Production** on both production connections (red, asks before running,
     auto-commit off); tick **Read-only connection** on `PROD read copy`.
5. Test connection. To be sure where you are: `select inet_server_addr(), pg_is_in_recovery(), current_user;`
   Production is `10.100.x.x` (read copy `true`, primary `false`); staging is `10.20.x.x`.

## Daily

`avni-db up readcopy`, work, `avni-db down readcopy`. Several databases can be open together; each keeps its
own port, and a sign-in for one database never opens another.

## Why a connection drops

- Idle for 15 minutes, or a transaction left open for 5: the database closes it. Reconnect; nothing to type.
- Your AWS sign-in has ended (8 hours): run `avni-db up …` again and sign in.
- The tunnel has been idle an hour, or open 8 hours: same.
- "PAM authentication failed": the login name is wrong, or you no longer have the tile for that database.
  The first time after this change, it can also mean your laptop is reusing AWS credentials from before it:
  run `rm -f ~/.aws/cli/cache/*.json`, then `avni-db up …` again. No new sign-in is needed.
- "The config profile … could not be found": your laptop kit is older than the write tiles. Run `install.sh` again.

## How it works

While a tunnel is open, `avni-db` asks AWS for a 15-minute token for your own login and keeps it in
`~/.pgpass` for that port, renewed every 10 minutes. It removes the line when the tunnel closes. AWS signs a
token only for a login named after your own sign-in, on the database your tile allows. The database records
every connection under your name.

The read login sees every organisation and cannot change anything. The write login can change rows in any
organisation, so a fix for one organisation still names that organisation in every statement, and follows
the data fix flow in avni-support-ops (someone other than the author reviews it; the author does not apply it).
A fix that must run as the organisation itself still uses that organisation's own login.

## For admins

A joiner: add them to `ops-readcopy-tunnel` (`people-runbook.md`), then create their two logins:

```
configure/laptop/avni-db-person add <email>              # production; add staging or prerelease to do those too
```

It runs as your admin sign-in, through Session Manager on the app server, as the app's database login; no
password reaches your laptop. `AVNI_DB_PERSON_PRINT=1` in front shows the SQL without sending it. Running `add`
again is harmless, and undoes a `lock`.

A leaver: take them out of the groups. Nothing in the database is needed: without the group, AWS gives them no
token, and the login cannot be used without one. Their AWS credentials keep working for up to 4 hours (read) or
1 hour (write); to stop them at once:

```
configure/laptop/avni-db-person lock <email>             # cannot sign in; open connections ended
```

`avni-db-person list` shows every personal login and whether it can sign in.

## When prerelease is rebuilt from a production snapshot

The logins come across with the data. Three things do not, and without them every personal login on the new
prerelease fails to sign in:

1. IAM sign-in on the new database: `--enable-iam-database-authentication` on the restore, or
   `aws rds modify-db-instance --db-instance-identifier <new name> --enable-iam-database-authentication --apply-immediately` after.
2. The new database's resource id (`aws rds describe-db-instances --db-instance-identifier <new name> --query 'DBInstances[0].DbiResourceId'`)
   in the `AvniPrereleaseDbWrite` permission set's `OwnDbLoginPrerelease` statement, then re-provision the set.
3. The new name in the `Avni-PrereleaseDbWriteTunnel` document (already a rule) and in `avni-db`'s `prerelease-write` line.

Check: `avni-db up prerelease-write`, then connect as your `_write` login.
