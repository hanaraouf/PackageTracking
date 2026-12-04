#!/bin/bash
set -e

DB_USER="$(cat /run/secrets/db_user)"
DB_PASS="$(cat /run/secrets/db_password)"

mongosh --quiet -u "$DB_USER" -p "$DB_PASS" --authenticationDatabase admin <<'EOF'
const slb = db.getSiblingDB('slb');

slb.users.createIndex({ email: 1 }, { unique: true });

slb.users.insertOne({
  name: "Admin",
  email: "admin@gmail.com",
  phone: "01000000000",
  password: "$2b$10$9cE6.265eNFtqpLut0y8t.qMH0TeIC5uf1oXn4sdXuDy4oZbMODXK",
  role: "admin",
  createdAt: new Date(),
  updatedAt: new Date()
});
EOF