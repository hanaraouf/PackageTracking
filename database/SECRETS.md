# Podman Secrets

Passwords are stored as Podman secrets, never in the code or in the images.
Create both secrets on your machine before starting any container.

| Secret name | Used by            | Mounted at               |
|-------------|--------------------|--------------------------|
| db_password | database, backend  | /run/secrets/db_password |
| jwt_secret  | backend            | /run/secrets/jwt_secret  |

The database username is not secret. It is the plain environment variable
`MONGO_INITDB_ROOT_USERNAME=admin` (database) and `DB_USER=admin` (backend).

## Create (Windows PowerShell)

    Set-Content -NoNewline -Path db_password.txt -Value "<password>"
    Set-Content -NoNewline -Path jwt_secret.txt -Value "<secret>"
    podman secret create db_password db_password.txt
    podman secret create jwt_secret jwt_secret.txt
    Remove-Item db_password.txt, jwt_secret.txt

## Create (Linux / macOS)

    printf '%s' '<password>' | podman secret create db_password -
    printf '%s' '<secret>' | podman secret create jwt_secret -

## Check

    podman secret ls

## Notes

- Use these exact secret names. The password and secret values can be anything you choose.
- `-NoNewline` / `printf '%s'` matter: a trailing line break would become part of the password.
- MongoDB sets the root password only the first time it starts with an empty volume.
  If you change `db_password` later, delete the volume first:
  `podman volume rm slb_db_data`
- To replace a secret: `podman secret rm <name>`, then create it again.