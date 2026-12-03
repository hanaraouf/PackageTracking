# PackageTracking
# Names and values set by Person 1 (Backend)

Only the items I decided. Everything not listed here is still open for the other members.

| Item | What I set |
|---|---|
| backend Image name and tag | `docker.io/hana6/slb-backend:1.0` |
| Backend port | `3000` (inside the container and published as `3000:3000`) |
| Backend container/service name | `backend` (the frontend's nginx should proxy to `http://backend:3000`) |
| Database hostname the backend expects | `database` (this is the default for `DB_HOST`. Change `DB_HOST` if the DB container gets a different name) |
| Database name | `packagetracking` |
| Database user | `admin` (`authSource=admin`) |
| Network name used in my testing | `slb-net` (Person 4 decides the final name, for example `slb_net`) |

## Environment variable names

| Variable | Purpose |
|---|---|
| `DB_HOST` | Database hostname |
| `DB_PORT` | Database port (`27017`) |
| `DB_NAME` | Database name |
| `DB_USER` | Database user |
| `DB_PASSWORD_FILE` | Path to the DB password secret: `/run/secrets/db_password` |
| `JWT_SECRET_FILE` | Path to the JWT secret: `/run/secrets/jwt_secret` |
| `PORT` | Backend port |
| `CORS_ORIGIN` | Allowed frontend origin |

Local-development fallbacks (do not use in containers): `DB_PASSWORD`, `JWT_SECRET`, `MONGODB_URI`.

## Secret names

| Secret | Used by |
|---|---|
| `db_password` | Database (`MONGO_INITDB_ROOT_PASSWORD_FILE`) and backend (`DB_PASSWORD_FILE`) |
| `jwt_secret` | Backend (`JWT_SECRET_FILE`) |

There is no separate `db_root_password`. The same `db_password` secret is used for both the database root user and the backend.

## Not set by me (still to decide)

- Frontend image name, tag, and port (Person 2)
- Database image name, tag, and container name (Person 3)
- Volume names, for example `db_data` (Person 3)
- Final network name and compose service names (Person 4)

# Names and values set by Person 2 (Frontend)

| Item | What I set |
|---|---|
| Frontend image name and tag | `docker.io/DOCKERHUB_USER/slb-frontend:1.0` |
| Frontend port | `8080` inside the container (nginx runs as non-root, so it can't use 80), published as `8080:8080` |
| Frontend container/service name | `frontend` |
| How the frontend reaches the backend | nginx forwards `/api/` to `BACKEND_URL`, default `http://backend:3000` |
| Health check | `GET /healthz` returns `200` |
| Secrets | none needed by the frontend |
| Backend `CORS_ORIGIN` | `http://localhost:8080` (not strictly needed, since the browser only talks to nginx) |

Details, build and run commands: [frontend/README.md](frontend/README.md)
