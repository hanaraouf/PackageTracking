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
| `openshift/frontend/` | Phase 3: frontend Deployment, Service, Route |
| `openshift/frontend/s2i/` | Phase 3 bonus: frontend ImageStream, BuildConfig, S2I Deployment |
| `openshift/pipeline/` | Phase 3 bonus: Tekton Pipeline, Tasks, PipelineRun, ServiceAccount |
| `openshift/deploy.sh` | Phase 3: deploys everything in the right order |
| `openshift/cleanup.sh` | Phase 3: removes everything again |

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
| Bash | Runs `openshift/deploy.sh` (Linux/macOS terminal, **Git Bash** on Windows, or the console's **Web Terminal**) |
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
| `podman build` + `podman push` | **BuildConfig** + **ImageStream** (S2I: OpenShift builds the image itself) |
| Running the commands by hand | **Pipeline** (OpenShift Pipelines / Tekton runs them for you) |

## Prepare the cluster

1. Log in to the Sandbox web console, click your username (top right), then **Copy login command**, then **Display Token**.
2. Paste the `oc login --token=... --server=...` line into a terminal. Do not share or commit the token.
3. Select the project and check you are in it:
   ```
   oc project            # shows the current project, e.g. <username>-dev
   oc get pods
   ```

Everything must be deployed into the same project, because the objects find each other by Service name. The YAML files contain no project name, so they work in any project.

## Quick start: deploy everything with one command

From the repository root (Git Bash on Windows):

```
bash openshift/deploy.sh
```

The script runs these steps in order and stops at the first error:

| Step | What it does |
|---|---|
| 1. Secrets | Creates `db-secret` and `jwt-secret` with random values. Existing secrets are kept, because MongoDB only reads its password the first time. |
| 2. Route + CORS | Creates the public Route `frontend`, then sets `CORS_ORIGIN` in `backend-config` to `https://<route host>`. |
| 3. Database | PVC, Service, Deployment; waits until MongoDB is running. |
| 4. Backend | Service, ImageStream, BuildConfig, `oc start-build` (S2I), then the Deployment. |
| 5. Frontend | Same as the backend. |
| 6. Pipeline | Installs the pipeline definitions (does not run it). |
| 7. Check | Lists the pods and calls `https://<route host>/healthz`. |

At the end it prints the app URL. The first run takes about 5 to 10 minutes, mostly for the two S2I builds.

Options:

```
MODE=images bash openshift/deploy.sh     # use the Docker Hub images instead of S2I builds (faster)
GIT_REF=my-branch bash openshift/deploy.sh   # build from another pushed branch (default: main)
```

The script is safe to run again: it updates what changed and restarts the backend and frontend.

To remove everything (keeps the database data and secrets unless `DELETE_DATA=1`):

```
bash openshift/cleanup.sh
```

The step-by-step sections below do the same thing by hand.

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
| Service (frontend) | `frontend` | port 8080 (named `http`) |
| Route | `frontend` | public `https://` address, the only way in from the internet |
| ImageStream / BuildConfig | `backend-s2i`, `frontend-s2i` | S2I builds |

## Database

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

## Backend

Files in `openshift/backend/`:

| File | Object | Purpose |
|---|---|---|
| `backend-configmap.yaml` | ConfigMap `backend-config` | `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `PORT`, `CORS_ORIGIN` |
| `backend-deployment.yaml` | Deployment `backend` | Runs `docker.io/hana6/slb-backend:1.0` |
| `backend-service.yaml` | Service `backend` | Internal address `backend:3000` |

How it works:

- **ConfigMap:** holds the non-secret settings. The Deployment loads every key as an environment variable with `envFrom`.
- **Secrets:** the database password comes from `db-secret`, and the token-signing secret from `jwt-secret`. Both are mounted as single files with `subPath` (`/run/secrets/db_password` and `/run/secrets/jwt_secret`), and the app reads them through `DB_PASSWORD_FILE` and `JWT_SECRET_FILE`. Create `jwt-secret` with a command, because its value must not be in the repository:
  ```
  oc create secret generic jwt-secret --from-literal=jwt_secret=<choose-a-secret>
  ```
- **Probes:** the readiness probe (`GET /health`) tells OpenShift when the pod may receive traffic, and the liveness probe (`GET /health`) restarts the pod if it stops responding.
- **Resources:** requests of `100m` CPU and `128Mi` memory (reserved), limits of `500m` CPU and `256Mi` memory (maximum).
- **CORS:** `CORS_ORIGIN` must be the public frontend Route URL (`https://...`, exact host, no trailing slash). `deploy.sh` sets it automatically; see [Route and CORS](#route-and-cors).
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

The public Route is created in [Route and CORS](#route-and-cors). Until then, tunnel into the Service:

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

1. The BuildConfig clones `https://github.com/hanaraouf/PackageTracking.git` (branch `main`, folder `backend`).
2. The `nodejs:22-ubi9` builder runs `npm install` on the source and produces an image that starts with `npm start`.
3. The image is pushed to the ImageStream as `backend-s2i:latest`.
4. The Deployment uses `image: backend-s2i:latest`. Because the ImageStream has `lookupPolicy.local: true`, OpenShift finds the image in its internal registry in the current project, so the file works in any project.
5. The `image.openshift.io/triggers` annotation on the Deployment rolls out the new image automatically after every build.

Run:

```
oc apply -f openshift/backend/s2i/backend-imagestream.yaml
oc apply -f openshift/backend/s2i/backend-buildconfig.yaml
oc start-build backend-s2i --follow
oc apply -f openshift/backend/s2i/backend-deployment-s2i.yaml
oc rollout status deployment/backend
```

The repository must be public and the branch must be pushed before the build. After a code change, push it, then run `oc start-build backend-s2i --follow`. The trigger rolls out the new image.

Both backend Deployments are named `backend`, so apply only one of them: the Docker Hub version or the S2I version.

Command-line shortcut that creates the same objects in one command:

```
oc new-app nodejs:22-ubi9~https://github.com/hanaraouf/PackageTracking.git#main --context-dir=backend --name=backend-s2i
```


## Frontend

Files in `openshift/frontend/`:

| File | Object | Purpose |
|---|---|---|
| `frontend-deployment.yaml` | Deployment `frontend` | Runs `docker.io/hala280/slb-frontend:2.0` (nginx, port 8080) |
| `frontend-service.yaml` | Service `frontend` | Internal address `frontend:8080`, port named `http` |
| `frontend-route.yaml` | Route `frontend` | The public `https://` address of the app |

How it works:

- The browser loads the Angular app from the frontend and sends every API call to `/api` on the **same address**. The frontend forwards `/api` to the `backend` Service, so the backend and database never need to be public.
- **Docker Hub image (nginx):** `BACKEND_URL` is `http://backend.<project>.svc.cluster.local:3000`. The project name is filled in from the pod's own namespace (`fieldRef`), because nginx needs the full DNS name.
- The image runs as non-root on port 8080, and its folders belong to group 0, because OpenShift runs containers as a random user in group 0.
- **Probes:** readiness and liveness both call `GET /healthz`.

### Frontend with Source-to-Image (bonus)

Files in `openshift/frontend/s2i/`: ImageStream `frontend-s2i`, BuildConfig `frontend-s2i`, and an S2I Deployment named `frontend` (apply only one of the two frontend Deployments).

1. The BuildConfig clones the repository (branch `main`, folder `frontend`) and builds with Red Hat's public Node.js 22 S2I builder, `registry.access.redhat.com/ubi9/nodejs-22:latest`. The cluster's own `nodejs:22-ubi9` image has Node 22.16, which is too old for Angular 22 (it needs 22.22.3 or newer).
2. The builder installs all packages, runs `npm run build` (the Angular production build), then removes the development packages.
3. The pod starts `node server.js` (a small Node server with no extra packages): it serves the built app, forwards `/api` to `http://backend:3000`, and answers `/healthz`.

```
oc apply -f openshift/frontend/frontend-service.yaml
oc apply -f openshift/frontend/s2i/frontend-imagestream.yaml
oc apply -f openshift/frontend/s2i/frontend-buildconfig.yaml
oc start-build frontend-s2i --follow
oc apply -f openshift/frontend/s2i/frontend-deployment-s2i.yaml
oc rollout status deployment/frontend
```

## Route and CORS

The Route is the only object reachable from the internet:

```
oc apply -f openshift/frontend/frontend-route.yaml
oc get route frontend          # HOST/PORT column = public address
```

- OpenShift generates the host name (`frontend-<project>.apps....`).
- `tls.termination: edge`: the OpenShift router handles HTTPS with the cluster certificate, then talks plain HTTP to the pod on port 8080.
- `insecureEdgeTerminationPolicy: Redirect`: `http://` requests are redirected to `https://`.

**CORS:** the backend only accepts browser requests from the address in `CORS_ORIGIN`. Set it to the Route address (exact host, `https://`, no trailing slash) and restart the backend, because it reads the ConfigMap only at start-up. `deploy.sh` does this automatically:

```
HOST=$(oc get route frontend -o jsonpath='{.spec.host}')
oc patch configmap backend-config --type=merge -p "{\"data\":{\"CORS_ORIGIN\":\"https://$HOST\"}}"
oc rollout restart deployment/backend
```

The file `backend-configmap.yaml` keeps a `localhost` placeholder, so after `oc apply -f backend-configmap.yaml` run the patch again (or rerun `deploy.sh`).

## Pipeline (bonus)

OpenShift Pipelines (Tekton) runs the whole build and deployment as one automated process. Files in `openshift/pipeline/`:

| File | Objects | Purpose |
|---|---|---|
| `pipeline-rbac.yaml` | ServiceAccount `slb-pipeline`, RoleBinding `slb-pipeline-edit` | The identity the pipeline runs as, with `edit` rights in this project |
| `tasks.yaml` | Tasks `slb-s2i-build`, `slb-rollout`, `slb-verify` | Reusable steps; each runs `oc` in the cluster's CLI image |
| `pipeline.yaml` | Pipeline `slb-pipeline` | Connects the tasks in order |
| `pipelinerun.yaml` | PipelineRun | One execution of the pipeline |

```
build-backend  ──> deploy-backend  ──┐
                                      ├──> verify
build-frontend ──> deploy-frontend ──┘
```

- **build-backend / build-frontend** (in parallel): `oc start-build ... --follow --wait` with the S2I BuildConfigs.
- **deploy-backend / deploy-frontend:** `oc rollout restart` and wait until the new pods are ready.
- **verify:** calls `https://<route>/healthz` (expects 200) and `POST /api/auth/login` with an unknown user (expects 401). A 401 can only come back if the frontend, backend and database are all working.

Run it (after `deploy.sh`, which installs the definitions):

```
oc apply -f openshift/pipeline/pipeline-rbac.yaml -f openshift/pipeline/tasks.yaml -f openshift/pipeline/pipeline.yaml
oc create -f openshift/pipeline/pipelinerun.yaml
oc get pipelinerun
```

`oc create` (not `apply`) is needed because the PipelineRun uses `generateName`, so every run gets a new name. Watch the run in the web console under **Pipelines → PipelineRuns** (or `tkn pipelinerun logs -f --last` if the `tkn` CLI is installed). To build another branch, change `GIT_REF` in `pipelinerun.yaml`.

## Kubernetes and OpenShift objects used

| Object | Used for | Files |
|---|---|---|
| **Deployment** | Keeps the right number of pods running and replaces them on updates or crashes | `*-deployment.yaml` |
| **Pod** | The running container(s); created by the Deployment, never written by hand | (none) |
| **Service** | A stable internal name and address in front of the pods (`database`, `backend`, `frontend`) | `*-service.yaml` |
| **Route** (OpenShift) | Public HTTPS address that sends outside traffic to a Service | `frontend-route.yaml` |
| **ConfigMap** | Non-secret settings, loaded as environment variables | `backend-configmap.yaml` |
| **Secret** | Passwords, mounted as files under `/run/secrets` | created by `deploy.sh` |
| **PersistentVolumeClaim** | Storage for MongoDB that survives pod restarts | `db-pvc.yaml` |
| **ImageStream** (OpenShift) | Tracks image versions in the internal registry | `s2i/*-imagestream.yaml` |
| **BuildConfig** (OpenShift) | How to build an image from GitHub source (S2I) | `s2i/*-buildconfig.yaml` |
| **Build** | One run of a BuildConfig | created by `oc start-build` |
| **Task / Pipeline / PipelineRun** (Tekton) | Automated build-and-deploy steps | `openshift/pipeline/` |
| **ServiceAccount / RoleBinding** | Identity and permissions for the pipeline | `pipeline-rbac.yaml` |

## Web console and CLI equivalents

Everything can be done in the web console or with `oc`. The YAML files are what both produce.

| Web console (Developer view) | `oc` command |
|---|---|
| **+Add → Container images** | `oc apply -f <deployment>.yaml -f <service>.yaml` |
| **+Add → Import from Git** (S2I) | `oc apply -f s2i/...` then `oc start-build <name> --follow` (or `oc new-app nodejs:22-ubi9~<repo-url> --context-dir=<folder>`) |
| Tick **Create a route** | `oc apply -f openshift/frontend/frontend-route.yaml` (or `oc expose service/frontend`) |
| **Secrets → Create → Key/value secret** | `oc create secret generic <name> --from-literal=<key>=<value>` |
| **ConfigMaps → Create** | `oc apply -f backend-configmap.yaml` |
| **PersistentVolumeClaims → Create** | `oc apply -f db-pvc.yaml` |
| **Topology → Start build** | `oc start-build <buildconfig> --follow` |
| **Pipelines → Start** | `oc create -f openshift/pipeline/pipelinerun.yaml` |
| Pod **Logs** tab | `oc logs deployment/<name>` |
| Any object → **YAML** tab | `oc get <type>/<name> -o yaml` |

## Check that it works

```
oc get pods                              # all 1/1 Running (build pods show Completed)
oc get route frontend                    # the public address
oc get buildconfig,imagestream,builds    # S2I bonus
oc get pipeline,pipelinerun              # pipeline bonus
```

Then open the Route address, register a user, log in, and create an order. Log in as `admin@gmail.com` / `Test@1234` to assign a courier, and as `courier1@gmail.com` / `Test@1234` to update the order.

## Developer Sandbox notes

- The Sandbox scales idle Deployments to zero after a while. Before testing or recording, run `oc get pods`. If something is missing, run `oc scale deployment/database deployment/backend deployment/frontend --replicas=1`, or rerun `deploy.sh`.
- The S2I builds clone the public GitHub repository, so the repository must stay public and the branch in `GIT_REF` must be pushed.
- If a build fails with `OOMKilled`, the Sandbox memory limit was too low for the Angular build: run `MODE=images bash openshift/deploy.sh` to use the Docker Hub images instead.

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

