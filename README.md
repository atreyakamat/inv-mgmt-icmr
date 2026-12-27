# inv-mgmt-icmr · Store register

Internal inventory management: stock as an append-only ledger across locations,
low-stock alerts, and a signed request workflow (submit → review → approve →
hand over). Dynamic role-based access, two-factor sign-in for everyone, and a
full audit log.

Stack: Next.js 16 (App Router) · TypeScript · Tailwind v4 · Supabase (Postgres,
Auth with TOTP MFA, RLS) · Netlify.

## How access works

| Role (default)  | Can                                                            |
| --------------- | -------------------------------------------------------------- |
| Admin (hidden)  | Create accounts, assign roles, edit roles, read the audit log  |
| Super User (1)  | Approve / modify / reject reviewed requests; manage accounts   |
| Validator       | Review requests (recommend / not), raise requests              |
| Store Manager   | Catalog, stock movements, hand items over, raise requests      |
| User            | View inventory, raise and follow own requests                  |

Roles are rows in `inventory.roles`; each holds a set of permission keys. Admin
and Super User are locked system roles. Anyone with `roles.manage` can create new
roles or re-mix the others from the Roles page. Every rule is enforced in the
database (RLS + security-definer functions), not only in the UI.

Every member must complete authenticator-app MFA; without it the database
returns nothing except their own profile row.

## Audit log and guide

- **Audit log** (Admin and Super User): every change and every sign-in, with
  who, when and what changed. Filter by kind, person, dates or item; download
  as CSV. Changes made outside the app (SQL Editor, psql) are flagged with the
  database login.
- **Seal**: each entry stores a SHA-256 hash of itself and the entry before it.
  "Check the seal" re-reads the whole log and reports the first entry that was
  edited or removed. The nightly backup job prints the latest seal in its log,
  outside the database, as an independent record.
- **Hidden Admin**: to everyone who cannot manage accounts, the Admin appears as
  an ordinary User (enforced by `inventory.directory()` in the database).
- **Guide**: a short tour of the menu on each member's first sign-in, tailored
  to their permissions, and a Guide page with step-by-step help. Content lives
  in `src/lib/guide.ts`; raise `TOUR_VERSION` to show an updated tour again.

## Run it offline (Docker)

Everything runs on your machine: Postgres, Supabase Auth (with authenticator
codes), the Data API, a mail catcher and the app. The same migrations and
row-level security as production; nothing points at the hosted project.

```bash
git clone https://github.com/atreyakamat/inv-mgmt-icmr && cd inv-mgmt-icmr
docker compose up --build --wait   # first run: a few minutes; returns when healthy
```

Needs Docker Desktop (Windows / macOS) or Docker Engine with Compose v2, and
ports 3000, 8000, 8025 and 54322 free. Stop with `Ctrl+C` or `docker compose down`.

| Open                    | What                                             |
| ----------------------- | ------------------------------------------------ |
| http://localhost:3000   | the app                                          |
| http://localhost:8025   | Mailpit: invite and password-reset emails land here |
| localhost:54322         | Postgres (`postgres` / `offline-dev-postgres-password`) |

Demo accounts, all with password `Inventory-Demo-2026`:

| Email                         | Role          |
| ----------------------------- | ------------- |
| admin@inventory.local         | Admin (hidden)|
| super@inventory.local         | Super User    |
| validator@inventory.local     | Validator     |
| store@inventory.local         | Store Manager |
| anil@ / sneha@ / kevin@inventory.local | User |

Two-factor: all demo accounts share **one** authenticator entry. Scan
`docker/demo-authenticator.png` once in Google Authenticator (it is also shown on
the sign-in page), or add the key `STOREREGISTERDEMOAUTHENTICATOR22` by hand.
People you invite from the People page enrol their own authenticator, exactly
as in production; their invite email lands in Mailpit. The seed adds 6
categories, 4 locations, 32 items, six weeks of stock movements and 18 requests
at every stage of the workflow, all with a real audit trail.

- Start over with fresh data: `docker compose down -v && docker compose up --wait`
- Check it is healthy: `docker compose ps` (all `healthy`, `setup` exited 0) or
  open http://localhost:3000/api/health
- Behind a proxy that intercepts HTTPS (npm fails with `SELF_SIGNED_CERT_IN_CHAIN`),
  build the two images with your proxy's CA, then start without rebuilding:
  ```bash
  docker build --secret id=npm_ca,src=ca.pem -t inv-mgmt-offline-setup docker/setup
  docker build --secret id=npm_ca,src=ca.pem -f docker/app/Dockerfile -t inv-mgmt-offline-app \
    --build-arg NEXT_PUBLIC_SUPABASE_URL=http://localhost:8000 \
    --build-arg NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=<ANON key from docker-compose.yml> .
  docker compose up --no-build
  ```
- All secrets in `docker-compose.yml` are throwaway local values. Never use
  them for a real deployment.

## Checks

Every pull request and every push to `main` runs, in GitHub Actions:

| Job | What it proves |
| --- | --- |
| Typecheck, lint, build | the app compiles with zero lint warnings |
| Database tests | 114 checks on RLS, roles, MFA gating, the request workflow, the audit seal and admin privacy |
| Offline stack + browser | `docker compose up` from scratch, then every role signs in and does its part in a real browser; fails on any browser error |

Run them locally:

```bash
npm run typecheck && npx eslint src --max-warnings=0
npm run test:db                      # needs a scratch Postgres (see the script)
docker compose up -d --build --wait && npm run test:e2e
```

## Local development

```bash
npm install
cp .env.example .env.local   # fill in from Supabase → Settings → API
npm run dev
```

The app reads the `inventory` schema. In Supabase → Settings → API → **Exposed
schemas**, add `inventory` (one-time).

### Database

Migrations live in `supabase/migrations/` and are applied to the project in
order. To run the test suite against a scratch Postgres:

```bash
supabase/tests/run.sh        # needs a local psql as the postgres superuser
```

### First admin

Accounts are never self-registered. Bootstrap the first Admin once, in the
Supabase SQL editor, after creating the auth user (Authentication → Users →
Invite):

```sql
insert into inventory.profiles (id, email, full_name, role_id)
select u.id, u.email, 'Your Name', r.id
from auth.users u, inventory.roles r
where u.email = 'you@company.com' and r.key = 'admin';
```

From then on, people are added from the People page.

## Deployment (Netlify)

Set the four environment variables from `.env.example` in the Netlify site
settings. `SUPABASE_SERVICE_ROLE_KEY` is secret: it is used only in
`src/app/(app)/people/actions.ts` to create accounts, ban deactivated users and
reset authenticators, and every such call is written to the audit log.

In Supabase → Authentication → URL configuration, add the site URL and
`https://<site>/auth/callback` to the redirect allow-list.

## Backups

`.github/workflows/db-backup.yml` dumps the `inventory` and `inventory_private`
schemas nightly, encrypts them with [age](https://age-encryption.org) and keeps
the file as a 90-day workflow artifact. **It does nothing until both repository
secrets exist** (Settings → Secrets and variables → Actions):

| Secret | Value |
| --- | --- |
| `SUPABASE_DB_URL` | Supabase → Connect → **Session pooler** connection string (port 5432), with the database password filled in. The direct connection does not work from GitHub. |
| `BACKUP_AGE_PUBLIC_KEY` | The `age1...` public key that `age-keygen -o backup.key` prints. Keep `backup.key` offline, in two places: it is the only way to open a backup. |

Then run it once by hand: Actions → Nightly database backup → Run workflow.
GitHub switches the schedule off after 60 days without a commit; the same page
has the button to turn it back on.

To restore into a project that already has the login accounts:

```bash
age -d -i backup.key inventory-<stamp>.dump.age > inventory.dump
pg_restore --no-owner --exit-on-error -d "$TARGET_DB_URL" inventory.dump
```

Login accounts live in Supabase's own `auth` schema, which this app shares with
another one, so they are **not** in the backup. In a new project, the accounts
have to exist with the same ids first, and the `inventory_sync_profile_email`
trigger and the grants in `supabase/migrations` have to be applied again.

CI rehearses the dump, the encryption and the restore on a test database for
every pull request (`scripts/backup/rehearse.sh`).
