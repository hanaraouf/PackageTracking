# PackageTracking (Phase 2: Podman, Phase 3: OpenShift)

A package delivery tracking app: customers create delivery orders, an admin assigns them to couriers, and couriers update each order until it is delivered.

- **Phase 2** runs the whole app in three Podman containers: **frontend**, **backend**, and **database**.
- **Phase 3** deploys the same app on **OpenShift** and exposes it through a public Route (see [Phase 3: OpenShift](#phase-3-openshift)).

## Project structure

| Path | Contents |
|---|---|
| `backend/` | Node.js/Express API and its `Containerfile` |
| `frontend/` | Angular app, nginx config, and its `Containerfile` |
| `database/` | MongoDB configuration and its `Containerfile` |
| `compose.yaml` | Runs all three containers together (Phase 2) |
| `openshift/database/` | Phase 3: database Secret, PVC, Deployment, Service |
| `openshift/backend/` | Phase 3: backend ConfigMap, Deployment, Service |
| `openshift/backend/s2i/` | Phase 3 bonus: backend ImageStream, BuildConfig, S2I Deployment |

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

---

# Phase 3: OpenShift

Phase 3 deploys the same three containers on OpenShift (Red Hat Developer Sandbox). Each part is described with Kubernetes objects in YAML files under `openshift/`, and the app is reached through a public Route.

## Tools needed

| Tool | Purpose |
|---|---|
| OpenShift cluster | The Red Hat Developer Sandbox (free) at https://developers.redhat.com/developer-sandbox |
| `oc` CLI | Sends the YAML files and commands to the cluster (download it from the console: `?` icon, then **Command line tools**) |
| Git | Clones this repository |
| Postman or `curl` | Tests the deployed API |

## Podman concepts and their OpenShift equivalents

| Phase 2 (Podman) | Phase 3 (OpenShift) |
|---|---|
| `podman run` | **Deployment** (keeps the pod running and restarts it if it crashes) |
| Container name on the network | **Service** (stable internal name and address) |
| `podman secret` | **Secret** |
| `-e VAR=value` | **ConfigMap** (settings) and **Secret** (passwords) |
| `podman volume` | **PVC** (PersistentVolumeClaim, a request for storage) |
| `-p 8080:8080` | **Route** (public URL) |

## Prepare the cluster

1. Log in to the Sandbox web console, click your username (top right), then **Copy login command**, then **Display Token**.
2. Paste the `oc login --token=... --server=...` line into a terminal. Do not share or commit the token.
3. Select the project and check you are in it:
   ```
   oc project hana6-dev
   oc get pods
   ```

All members must deploy into the same project, because the objects find each other by Service name.

## Naming contract

These names must match across all YAML files.

| Object | Name | Details |
|---|---|---|
| Service (database) | `database` | port 27017, internal only |
| Service (backend) | `backend` | port 3000, internal only |
| Secret (database password) | `db-secret` | key `db_password` |
| Secret (JWT) | `jwt-secret` | key `jwt_secret` |
| ConfigMap (backend) | `backend-config` | non-secret backend settings |
| PVC | `db-data` | 1Gi, `ReadWriteOnce` |

## Database (Member 1)

Files in `openshift/database/`:

| File | Object | Purpose |
|---|---|---|
| `db-secret.yaml` | Secret `db-secret` | Holds the MongoDB root password (key `db_password`) |
| `db-pvc.yaml` | PVC `db-data` | 1Gi of storage that survives pod restarts |
| `db-deployment.yaml` | Deployment `database` | Runs `docker.io/salmaelnahas123/slb-database:1.0` with the PVC at `/data/db` |
| `db-service.yaml` | Service `database` | Internal address `database:27017` |

How it works:

- **Secret:** the file in the repository contains only a placeholder value. Create the real secret with a command and do not apply the placeholder:
  ```
  oc create secret generic db-secret --from-literal=db_password=<choose-a-password>
  ```
- **PVC and PV:** the PVC asks the cluster for storage and OpenShift provides a PersistentVolume that satisfies it. The data lives there, so deleting the pod does not delete the users and orders.
- **Deployment:** uses the `Recreate` strategy, because the volume can only be used by one pod at a time. The password is mounted as a single file with `subPath`, because mounting the whole `/run/secrets` folder breaks on OpenShift:
  ```yaml
  - name: db-password
    mountPath: /run/secrets/db_password
    subPath: db_password
    readOnly: true
  ```
  `MONGO_INITDB_ROOT_PASSWORD_FILE` points at that file. `HOME=/tmp` is set because OpenShift runs the container as a random non-root user.
- **Schema and seed data:** the database image (`database/init/init-db.sh`) creates the unique email index and the admin and courier accounts the first time it starts with an empty volume.
- **Service:** the default type is `ClusterIP`, so the database is reachable only from inside the cluster. It has no Route, so the internet can never reach it. Only the backend talks to it.

## Backend (Member 2)

Files in `openshift/backend/`:

| File | Object | Purpose |
|---|---|---|
| `backend-configmap.yaml` | ConfigMap `backend-config` | `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `PORT`, `CORS_ORIGIN` |
| `backend-deployment.yaml` | Deployment `backend` | Runs `docker.io/hana6/slb-backend:1.0` |
| `backend-service.yaml` | Service `backend` | Internal address `backend:3000` |

How it works:

- **ConfigMap:** holds the non-secret settings. The Deployment loads every key as an environment variable with `envFrom`.
- **Secrets:** the database password comes from Member 1's `db-secret`, and the token-signing secret from `jwt-secret`. Both are mounted as single files with `subPath` (`/run/secrets/db_password` and `/run/secrets/jwt_secret`), and the app reads them through `DB_PASSWORD_FILE` and `JWT_SECRET_FILE`. Create `jwt-secret` with a command, because its value must not be in the repository:
  ```
  oc create secret generic jwt-secret --from-literal=jwt_secret=<choose-a-secret>
  ```
- **Probes:** the readiness probe (`GET /health`) tells OpenShift when the pod may receive traffic, and the liveness probe (`GET /health`) restarts the pod if it stops responding.
- **Resources:** requests of `100m` CPU and `128Mi` memory (reserved), limits of `500m` CPU and `256Mi` memory (maximum).
- **CORS:** `CORS_ORIGIN` must be the public frontend Route URL (`https://...`). After changing it, apply the ConfigMap and restart the backend:
  ```
  oc apply -f openshift/backend/backend-configmap.yaml
  oc rollout restart deployment/backend
  ```
- **Restart behaviour:** if the database is not ready, the backend exits and OpenShift restarts it until MongoDB answers.

### Deploy the database and backend

Run from the repository root, in this order. The database must exist before the backend can connect.

```
# Database
oc create secret generic db-secret --from-literal=db_password=<choose-a-password>
oc apply -f openshift/database/db-pvc.yaml
oc apply -f openshift/database/db-deployment.yaml
oc apply -f openshift/database/db-service.yaml

# Backend
oc create secret generic jwt-secret --from-literal=jwt_secret=<choose-a-secret>
oc apply -f openshift/backend/backend-configmap.yaml
oc apply -f openshift/backend/backend-deployment.yaml
oc apply -f openshift/backend/backend-service.yaml
```

Check:

```
oc get pods
oc get svc
oc logs deployment/backend
```

Both pods should be `1/1 Running`, and the backend log should show `MongoDB connected` and `API running`.

### Test the backend API

The public Route is created in the Routes section below. Until then, tunnel into the Service:

```
oc port-forward svc/backend 3000:3000
curl http://localhost:3000/health
```

Then use Postman against `http://localhost:3000` (register, login, orders, admin and courier requests, and a CORS check with an `Origin` header).

## Backend with Source-to-Image (bonus)

Source-to-Image (S2I) lets OpenShift build the backend image itself from the GitHub source, so no image has to be built locally or pushed to Docker Hub.

Files in `openshift/backend/s2i/`:

| File | Object | Purpose |
|---|---|---|
| `backend-imagestream.yaml` | ImageStream `backend-s2i` | OpenShift's list of image versions; the build writes into it |
| `backend-buildconfig.yaml` | BuildConfig `backend-s2i` | Clones the repository and builds with the `nodejs:22-ubi9` builder |
| `backend-deployment-s2i.yaml` | Deployment `backend` | Same as `backend-deployment.yaml` but uses the image from the ImageStream |

How it works:

1. The BuildConfig clones `https://github.com/hanaraouf/PackageTracking.git` (branch `salma`, folder `backend`).
2. The `nodejs:22-ubi9` builder runs `npm install` on the source and produces an image that starts with `npm start`.
3. The image is pushed to the ImageStream as `backend-s2i:latest`.
4. The Deployment pulls `image-registry.openshift-image-registry.svc:5000/hana6-dev/backend-s2i:latest` from OpenShift's internal registry.

Run:

```
oc apply -f openshift/backend/s2i/backend-imagestream.yaml
oc apply -f openshift/backend/s2i/backend-buildconfig.yaml
oc start-build backend-s2i --follow
oc apply -f openshift/backend/s2i/backend-deployment-s2i.yaml
oc rollout status deployment/backend
```

The repository must be public and the branch must be pushed before the build. After a code change, push it, then run `oc start-build backend-s2i --follow` and `oc rollout restart deployment/backend`.

Both backend Deployments are named `backend`, so apply only one of them: the Docker Hub version or the S2I version.

Command-line shortcut that creates the same objects in one command:

```
oc new-app nodejs:22-ubi9~https://github.com/hanaraouf/PackageTracking.git#salma --context-dir=backend --name=backend-s2i
```


## Useful `oc` commands

| Command | Purpose |
|---|---|
| `oc get pods` | List pods and their status |
| `oc logs deployment/<name>` | Show a Deployment's logs (`--previous` shows the crashed container) |
| `oc describe pod -l app=<name>` | Show details and events of a pod |
| `oc get events` | Show recent cluster events |
| `oc get endpoints <service>` | Show which pods a Service sends traffic to |
| `oc rollout restart deployment/<name>` | Restart a Deployment |
| `oc scale deployment/<name> --replicas=1` | Start a Deployment that was scaled to zero |

