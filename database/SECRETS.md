# Podman Secrets

| Secret name | Used by           | Mounted at               |
|-------------|-------------------|--------------------------|
| db_user     | database, backend | /run/secrets/db_user     |
| db_password | database, backend | /run/secrets/db_password |

Create (PowerShell):

    [IO.File]::WriteAllText("$PWD\u.txt","<user>")
    [IO.File]::WriteAllText("$PWD\p.txt","<password>")
    podman secret create db_user u.txt
    podman secret create db_password p.txt
    Remove-Item u.txt, p.txt

Create (Linux/macOS):

    printf '<user>' | podman secret create db_user -
    printf '<password>' | podman secret create db_password -