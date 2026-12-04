#!/bin/bash
set -e

mongosh --quiet -u "$MONGO_INITDB_ROOT_USERNAME" \
  -p "$(cat /run/secrets/db_password)" --authenticationDatabase admin <<'EOF'
const app = db.getSiblingDB('packagetracking');
const now = new Date();
const hash = "$2b$10$n4iAhNoEMzEANVuzcyQ2uOwp78ZCHhhJkbdzQi2YVAr4edafQk8su";

app.users.createIndex({ email: 1 }, { unique: true });

app.users.insertMany([
  { name: "Admin",     email: "admin@gmail.com",    phone: "01000000001", password: hash, role: "admin",   createdAt: now, updatedAt: now },
  { name: "Courier 1", email: "courier1@gmail.com", phone: "01000000002", password: hash, role: "courier", createdAt: now, updatedAt: now },
  { name: "Courier 2", email: "courier2@gmail.com", phone: "01000000003", password: hash, role: "courier", createdAt: now, updatedAt: now }
]);
EOF