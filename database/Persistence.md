# Volume Persistence Proof

Volume: `slb-db-data`, mounted at `/data/db`

1. Started the container with the named volume.
2. Inserted test order `TEST123` into `slb.orders` (screenshot 03).
3. `podman volume inspect slb-db-data` (screenshot 04).
4. `podman rm -f slb-db` removed the container; the volume remained (screenshot 05).
5. Recreated the container with the same volume.
6. Queried again: `TEST123` and the admin user still exist (screenshot 06).

Screenshots are in `database/screenshots/`.