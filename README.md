# PackageTracking (Phase 2: Podman)

A package delivery tracking app: customers create delivery orders, an admin assigns them to couriers, and couriers update each order until it is delivered.
This phase runs the whole app in three Podman containers: **frontend**, **backend**, and **database**.

## Project structure

| Path | Contents |
|---|---|
| `backend/` | Node.js/Express API and its `Containerfile` |
| `frontend/` | Angular app, nginx config, and its `Containerfile` |
| `database/` | MongoDB configuration and its `Containerfile` |
| `compose.yaml` | Runs all three containers together |

## How the containers connect

```
Browser ──> frontend (nginx, :8080) ──/api──> backend (:3000) ──> database (MongoDB, :27017)
                         all three on the Podman network "slb-net"
```

- The browser only talks to the frontend. nginx forwards every `/api` request to `http://backend:3000`, so no CORS setup is needed.
- Containers find each other by name (`backend`, `database`) through the Podman network.
- The database is not published to the host; only the backend can reach it.

## Images

| Service | Image | Container port |
|---|---|---|
| frontend | `docker.io/hala280/slb-frontend:1.0` | 8080 |
| backend | `docker.io/hana6/slb-backend:1.0` | 3000 |
| database | built from `./database` (based on the official MongoDB image) | 27017 |

Docker Hub links:
https://hub.docker.com/r/hana6/slb-backend
https://hub.docker.com/r/hala280/slb-frontend
https://hub.docker.com/r/salmaelnahas123/slb-database


## Configuration

### Backend environment variables

| Variable | Value |
|---|---|
| `DB_HOST` | `database` |
| `DB_PORT` | `27017` |
| `DB_NAME` | `packagetracking` |
| `DB_USER` | `admin` |
| `DB_PASSWORD_FILE` | `/run/secrets/db_password` |
| `JWT_SECRET_FILE` | `/run/secrets/jwt_secret` |
| `PORT` | `3000` |
| `CORS_ORIGIN` | `http://localhost:8080` |

`DB_PASSWORD`, `JWT_SECRET` and `MONGODB_URI` are fallbacks for local development only. Do not use them in containers.

### Frontend environment variables

| Variable | Default | Purpose |
|---|---|---|
| `BACKEND_URL` | `http://backend:3000` | Where nginx forwards `/api` requests |

### Database environment variables

| Variable | Value |
|---|---|
| `MONGO_INITDB_ROOT_USERNAME` | `admin` |
| `MONGO_INITDB_ROOT_PASSWORD_FILE` | `/run/secrets/db_password` |
| `MONGO_INITDB_DATABASE` | `packagetracking` |

### Secrets

Passwords are stored as Podman secrets, never in the code or the images.

| Secret | Used by |
|---|---|
| `db_password` | database (root password) and backend (to connect) |
| `jwt_secret` | backend (signs login tokens) |

Secrets live only on the machine that creates them, so create both before starting
any container. The values are examples: choose your own. If you change `db_password`
after the first start, delete the volume (`podman volume rm slb_db_data`), because
MongoDB sets its root password only on first start.
Details: [database/SECRETS.md](database/SECRETS.md)

### Volume

| Volume | Mounted at | Purpose |
|---|---|---|
| `slb_db_data` | `/data/db` in the database container | Keeps all users and orders when containers are removed |

## Requirements

- Podman 5 or newer
- On Windows or macOS, start the Podman machine first:
  ```
  podman machine init
  podman machine start
  ```
- A compose provider for `podman compose`, for example:
  ```
  pip install podman-compose
  ```

## Build and push the images

Run from the repository root:

```
podman build -t docker.io/hana6/slb-backend:1.0 ./backend
podman build -t docker.io/hala280/slb-frontend:1.0 ./frontend
podman build --format docker -t docker.io/salmaelnahas123/slb-database:1.0 ./database

podman login docker.io
podman push docker.io/hana6/slb-backend:1.0
podman push docker.io/hala280/slb-frontend:1.0
podman push docker.io/salmaelnahas123/slb-database:1.0
```

## Approach 1: Run without Compose

### 1. Create the network, volume and secrets

```
podman network create slb-net
podman volume create slb_db_data
```

Windows (PowerShell). `-NoNewline` matters: a trailing line break would become part of the password.

```
Set-Content -NoNewline -Path db_password.txt -Value "DBpass123"
Set-Content -NoNewline -Path jwt_secret.txt -Value "jwt123"
podman secret create db_password db_password.txt
podman secret create jwt_secret jwt_secret.txt
Remove-Item db_password.txt, jwt_secret.txt
```

Linux / macOS:

```
printf '%s' 'DBpass123' | podman secret create db_password -
printf '%s' 'jwt123' | podman secret create jwt_secret -
```

### 2. Start the database

```
podman run -d --name database --network slb-net -v slb_db_data:/data/db --secret db_password -e MONGO_INITDB_ROOT_USERNAME=admin -e MONGO_INITDB_ROOT_PASSWORD_FILE=/run/secrets/db_password -e MONGO_INITDB_DATABASE=packagetracking docker.io/salmaelnahas123/slb-database:1.0
```

### 3. Start the backend

Wait a few seconds for MongoDB to start, then:

```
podman run -d --name backend --network slb-net -p 3000:3000 --secret db_password --secret jwt_secret -e DB_HOST=database -e DB_PORT=27017 -e DB_NAME=packagetracking -e DB_USER=admin -e DB_PASSWORD_FILE=/run/secrets/db_password -e JWT_SECRET_FILE=/run/secrets/jwt_secret -e PORT=3000 -e CORS_ORIGIN=http://localhost:8080 docker.io/hana6/slb-backend:1.0
```

`podman logs backend` should show `MongoDB connected` and `API running`. If the backend stopped because the database was not ready yet, run `podman start backend`.

### 4. Start the frontend

```
podman run -d --name frontend --network slb-net -p 8080:8080 docker.io/hala280/slb-frontend:1.0
```

### 5. admin and courier accounts

Nothing to run. The database image seeds the admin and two courier accounts
automatically the first time it starts with an empty volume
(see `database/init/init-db.sh`).

### 6. Check that everything works

```
curl http://localhost:8080/healthz
curl http://localhost:3000/health
```

(On Windows PowerShell, use `curl.exe`.) Then open http://localhost:8080, register a user, log in, and create an order.

### Stop and remove

```
podman rm -f frontend backend database
```

The data stays in the `slb_db_data` volume. To delete everything:

```
podman volume rm slb_db_data
podman network rm slb-net
podman secret rm db_password jwt_secret
```

## Approach 2: Run with Compose

Remove the Approach 1 containers first (`podman rm -f frontend backend database`),
otherwise the container names and ports clash.

Create the two secrets first (step 1 above). Compose uses them as external secrets. Then:

```
podman compose up -d
podman compose ps
```

Open http://localhost:8080.

Stop:

```
podman compose down
```

`podman compose down` keeps the database volume. Add `-v` to delete it as well.

## Check data persistence

1. Register a user and create an order.
2. Remove the containers: `podman rm -f frontend backend database` (or `podman compose down`).
3. Start them again with the same commands.
4. Log in again. The user and the order are still there, because they are stored in the `slb_db_data` volume.

## Test accounts

Created by the database image (`database/init/init-db.sh`). All use the password `Test@1234`.

| Email | Role |
|---|---|
| `admin@gmail.com` | admin |
| `courier1@gmail.com` | courier |
| `courier2@gmail.com` | courier |

Customers register through the app.

## Container best practices used

- Multi-stage builds: build tools stay in the build stage, only the output goes into the final image.
- Small base images (Alpine / minimal).
- Production dependencies only.
- Containers run as non-root users.
- `.containerignore` keeps `node_modules`, `.git` and local files out of the build.
- Passwords come from Podman secrets, not from the code or the images.

More details: [backend/README.md](backend/README.md), [frontend/README.md](frontend/README.md)
