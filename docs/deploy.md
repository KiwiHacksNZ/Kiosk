# Deploying on Orchard

The dashboard is one container and one Postgres database. There is no Redis and no job
worker. The container listens on port **8080**, answers health checks at **`/up`**, and
prepares its own database when it starts. It uses about 120 MB of memory.

These steps use `kiosk.example.com` for the dashboard and `orchard.example.com` for
Orchard. Orchard's own documentation is at <https://docs.orchard.hackclub.com>.

## Before you start

**Choose the final address now.** Kiosks remember it. Changing it later means setting each
one up again.

- One level under your domain, such as `kiosk.example.com`. Cloudflare's free certificate
  does not cover `kiosk.apps.example.com`.
- Do not put Cloudflare Access, a bot challenge, "Under Attack" mode or Orchard's own
  protection in front of it. Kiosks use `/install`, `/install/*`, `/device/*` and `/cable`
  and cannot answer a challenge. They have their own login, and so does the dashboard.

**Register a KiwiHacks sign-in application** with this redirect address, and keep the client
ID and secret:

```
https://kiosk.example.com/auth/kiwihacks/callback
```

**Make a secret** for `SECRET_KEY_BASE`:

```sh
openssl rand -hex 64
```

## 1. Orchard and the tunnel

Skip this if Orchard already runs behind your tunnel.

On the VPS (Ubuntu 24.04 or newer, 40 GB of disk, 8 GB of memory recommended and 2 GB at
least), with a tunnel made under Cloudflare Zero Trust > Networks > Tunnels:

```sh
curl -fsSL https://assets.orchard.my/install.sh -o orchard-install.sh
sudo bash orchard-install.sh   # choose tunnel mode; it asks for the domain and tunnel token
```

Give the tunnel two public host names, both going to
`http://traefik.traefik.svc.cluster.local:80`:

- `orchard.example.com`
- `*.example.com`

Add a proxied `CNAME` for `*` pointing at `<tunnel-id>.cfargotunnel.com`. WebSockets need no
setting.

## 2. The database

In your Orchard project: **New app > Postgres**. Name it `kiosk`, choose version 17 and 5 GB
of storage.

Turn on backups if your Orchard has S3 storage set up. The database holds everything:
settings, people, the kiosks' logins and the activity log.

## 3. The shared variables

`score.yaml` tells Orchard what the app needs: its port, its database and where each variable
comes from. The values live in Orchard, never in this repository.

In the project, open **Variables**, pick the same environment as the database, and add these under
**Shared variables**:

| | |
|---|---|
| `KIOSK_APP_URL` | `https://kiosk.example.com`, exactly, with no slash at the end |
| `KIOSK_SECRET_KEY_BASE` | The secret from above. Mark it as secret |
| `KIOSK_KIWIHACKS_CLIENT_ID` | |
| `KIOSK_KIWIHACKS_CLIENT_SECRET` | Mark it as secret |
| `ADMIN_EMAILS` | Your KiwiHacks account's address. Separate several with commas |

Do this and make the database before the app. `score.yaml` connects to a database named `kiosk`, and
if there is none Orchard makes one of its default size.

## 4. The app

1. **New app > GitHub repository**, `KiwiHacksNZ/Kiosk`, branch `main`, named `kiosk`. The form
   should show that it found `score.yaml`.
2. Build with the **Dockerfile**. Leave the variables empty.
3. Networking: port **8080**, reach **Public link**. Not "Private link": that asks for an
   Orchard sign-in, which a kiosk cannot do.
4. Resources: 512 MB of memory, half a CPU, one replica.
5. **Deploy.**

The app's **Variables** should now list six, all of them references, including `DATABASE_URL`. If
they are missing, add them by hand from `score.yaml`, with **Use a resource** for `DATABASE_URL`.

Then, because `score.yaml` does not cover them:

- **Network > Domains > Add domain:** `kiosk.example.com`, port 8080, protection **None**.
- **Settings > Health checks:** HTTP, path `/up`, port 8080, with the startup check on.
- **Settings > Deploy behavior:** turn on auto-deploy for `main` if you want each push to go
  live. It needs Orchard's GitHub App on the repository.

With auto-deploy, a push also applies changes to `score.yaml`. On Orchard servers with
[this bug](https://github.com/hackclub/orchard/issues/83) that only happens if the account that made
the app has an `externalAuthId`, which `/apiv1/auth/me` on your Orchard shows.

### The same with the CLI

```sh
orchard auth login --api-url https://orchard.example.com
orchard project create --name kiosk
orchard use project kiosk

orchard db create --name kiosk --pg-major 17 --storage 5Gi --wait

# shared.env and secret.env hold the variables above, one KEY=value per line. Do not commit them.
orchard env vars set --file shared.env
orchard env vars set --file secret.env --secret

orchard deploy create --github KiwiHacksNZ/Kiosk#main --name kiosk \
  --port 8080 --memory 512Mi --cpu 500 --wait
orchard deploy list            # shows the app's ID
orchard deploy env get APP_ID  # shows the six references

orchard deploy health-check set APP_ID --enabled --type http --path /up --port 8080 --startup
orchard domain create --deployment APP_ID --host kiosk.example.com --service-port 8080
orchard domain list --deployment APP_ID              # shows the domain's ID
orchard domain protection set DOMAIN_ID --mode none
orchard logs APP_ID -f
```

## 5. Check it

```sh
curl -i https://kiosk.example.com/up                      # 200
curl -s https://kiosk.example.com/install | grep SERVER=  # SERVER="https://kiosk.example.com"
```

If either shows a sign-in page or a challenge, the domain is still protected, by Orchard or by
Cloudflare. Then open the address and sign in. You should be an admin.

## 6. The first kiosk

1. **Add kiosk** and note the code.
2. On a Debian 13 machine without a desktop, as root:
   `wget -qO- https://kiosk.example.com/install | bash`
3. It restarts, and the dashboard shows it as **Online**.
4. Press **Panic**. The dashboard should go from "Shutting down" to "Shut down" within a couple
   of seconds. Then **Reopen**. This proves the live connection works through the tunnel.

More in [devices.md](devices.md).

## Updating

Push to `main`, or press **Rebuild**. Kiosks carry on while the dashboard restarts and reconnect
by themselves. A kiosk that is shut down stays shut down.

If something under `device/` changed, kiosks take it the next time they start. Restart one, or
press **Update software** on it, and see that it comes back before the rest do.

To go back: `orchard deploy rollback APP_ID --yes`. A rollback does not undo database changes, so
make a backup before a big update: `orchard db backup create DB_ID --wait`.

## If something is wrong

| | |
|---|---|
| The app will not start | Read its logs. Usually a shared variable is missing or misspelt, or `DATABASE_URL` is missing |
| "Blocked host", or 403 on every page | `APP_URL` is not exactly the address you opened |
| Sign-in fails | The redirect address does not match, or the client ID or secret is wrong |
| "No access" after signing in | Your address is not in `ADMIN_EMAILS`. Fix it and sign in again |
| Kiosks enrol, then stay offline | Something in front is blocking `/cable`. Turn off protection and challenges |
| Setting up many kiosks at once is refused | Codes are limited to 10 tries a minute from one address. Wait a minute |

## Without Orchard

Any host that runs a container will do. Build the `Dockerfile`, set the variables in
`.env.example`, send HTTPS traffic to port 8080 with WebSockets allowed, and run one copy.
