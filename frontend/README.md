# Frontend (Angular + nginx), Person 2

## How it works

- **Stage 1** (`node:22-alpine`) installs dependencies and builds the Angular app.
- **Stage 2** (`nginx-unprivileged:1.28-alpine`) contains only the built files and nginx. No Node, npm or source code. It runs as non-root user `101` and listens on port `8080`.
- The app calls `/api/...` on its own address. nginx forwards every `/api/` request to `BACKEND_URL` (default `http://backend:3000`). The browser never calls the backend directly, so **no CORS setup is needed**.
- nginx looks up `backend` through the Podman network DNS on each request, so the frontend can start before the backend and keeps working if the backend container is recreated.
- Angular routes (`/login`, `/my-orders`, `/orders/:id`, ...) work on page refresh because nginx falls back to `index.html`.

## Values set by Person 2

| Item | Value |
|---|---|
| Image name and tag | `docker.io/DOCKERHUB_USER/slb-frontend:1.0` |
| Container port | `8080` |
| Published port | `8080:8080` (open http://localhost:8080) |
| Container / service name | `frontend` |
| Environment variable | `BACKEND_URL` (default `http://backend:3000`) |
| Health check | `GET /healthz` returns `200 ok` |
| Secrets | None. The frontend holds no passwords or keys. |

The backend should set `CORS_ORIGIN=http://localhost:8080`. It isn't strictly needed, because requests go through nginx, but it keeps the setting accurate.

## Build and push

Run from the repository root:

```
podman build -t docker.io/DOCKERHUB_USER/slb-frontend:1.0 ./frontend
podman login docker.io
podman push docker.io/DOCKERHUB_USER/slb-frontend:1.0
```

## Run (manual approach)

The backend must be on the same network with the name `backend`:

```
podman run -d --name frontend --network slb-net -p 8080:8080 docker.io/DOCKERHUB_USER/slb-frontend:1.0
```

If the backend container has another name: add `-e BACKEND_URL=http://<name>:3000`.

Check: `curl http://localhost:8080/healthz` prints `ok`, then open http://localhost:8080 in the browser.

## Local development (without containers)

```
cd frontend
npm install
npx ng serve
```

`ng serve` uses `src/environments/environment.development.ts`, which calls the backend directly at `http://localhost:3000/api`. The container build uses `src/environments/environment.ts` (`/api`).
