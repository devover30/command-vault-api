# command-vault-api

A minimal REST API for storing, searching, and managing terminal commands.  
Built with **Rust · Axum · SQLx · SQLite**, packaged as a single Alpine Docker image.

---

## Table of Contents

- [Quick Start](#quick-start)
- [Project Structure](#project-structure)
- [API Endpoints](#api-endpoints)
  - [List / Search Commands](#1-list--search-commands)
  - [Create a Command](#2-create-a-command)
  - [Update a Command](#3-update-a-command)
  - [Delete a Command](#4-delete-a-command)
- [Data Model](#data-model)
- [Running Locally](#running-locally)
- [Docker](#docker)
  - [First-time Build Setup](#first-time-build-setup)
  - [Makefile Reference](#makefile-reference)
  - [build.sh Reference](#buildsh-reference)
  - [Packaging as a Tar](#packaging-as-a-tar)
- [Database Migrations](#database-migrations)
- [Environment Variables](#environment-variables)

---

## Quick Start

```bash
# 1. install sqlx CLI (once)
cargo install sqlx-cli --features sqlite

# 2. generate .sqlx/ offline snapshots + local dev db
make prepare

# 3. run locally
cargo run
# API is live at http://localhost:3000

# — or — run via Docker
make tar        # build image + save as .tar
make up         # docker compose up -d
```

---

## Project Structure

```
command-vault-api/
├── src/
│   └── main.rs                          # all route handlers
├── migrations/
│   ├── 0001_init.up.sql                 # creates commands table
│   ├── 0001_init.down.sql               # drops commands table
│   ├── 0002_add_copy_count.up.sql       # adds copy_count column
│   └── 0002_add_copy_count.down.sql     # removes copy_count column
├── .sqlx/                               # sqlx offline query snapshots (commit to git)
├── Dockerfile                           # multi-stage Alpine build
├── docker-compose.yml
├── Makefile
├── build.sh
└── Cargo.toml
```

---

## API Endpoints

Base URL: `http://localhost:3000`

| Method   | Path             | Description              |
|----------|------------------|--------------------------|
| `GET`    | `/commands`      | list all commands        |
| `GET`    | `/commands?search=<query>` | search by keyword |
| `POST`   | `/commands`      | create a new command     |
| `PUT`    | `/commands/:id`  | update a command         |
| `DELETE` | `/commands/:id`  | delete a command         |

---

### 1. List / Search Commands

**`GET /commands`** — returns all commands ordered by newest first.

```bash
curl http://localhost:3000/commands
```

**`GET /commands?search=<query>`** — filters by keyword across `description`, `command`, and `tags`.

```bash
curl "http://localhost:3000/commands?search=docker"
curl "http://localhost:3000/commands?search=network"
```

**Response `200 OK`:**

```json
[
  {
    "id": 1,
    "description": "show running docker containers",
    "command": "docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'",
    "tags": "docker,containers",
    "created_at": "2026-06-04 10:00:00"
  }
]
```

Returns an empty array `[]` when nothing matches — never a 404.

---

### 2. Create a Command

**`POST /commands`**

```bash
curl -X POST http://localhost:3000/commands \
  -H "Content-Type: application/json" \
  -d '{
    "description": "list open ports",
    "command": "sudo lsof -i -P -n | grep LISTEN",
    "tags": "network,ports"
  }'
```

**Request body:**

| Field         | Type   | Required | Description                          |
|---------------|--------|----------|--------------------------------------|
| `description` | string | ✅ yes   | human-readable label                 |
| `command`     | string | ✅ yes   | the actual terminal command          |
| `tags`        | string | ❌ no    | comma-separated tags e.g. `"docker,network"` |

**Response `201 Created`:**

```json
{
  "id": 2,
  "description": "list open ports",
  "command": "sudo lsof -i -P -n | grep LISTEN",
  "tags": "network,ports",
  "created_at": "2026-06-04 10:05:00"
}
```

---

### 3. Update a Command

**`PUT /commands/:id`** — all fields are optional; omitted fields keep their existing value.

```bash
curl -X PUT http://localhost:3000/commands/2 \
  -H "Content-Type: application/json" \
  -d '{
    "tags": "network,ports,debug"
  }'
```

**Request body** (all optional):

| Field         | Type   | Description                  |
|---------------|--------|------------------------------|
| `description` | string | new description              |
| `command`     | string | new command string           |
| `tags`        | string | new comma-separated tags     |

**Response `200 OK`:** returns the full updated command object (same shape as create).

**Response `404 Not Found`:** when `:id` does not exist.

---

### 4. Delete a Command

**`DELETE /commands/:id`**

```bash
curl -X DELETE http://localhost:3000/commands/2
```

**Response `204 No Content`:** command deleted successfully.  
**Response `404 Not Found`:** when `:id` does not exist.

---

## Data Model

```sql
CREATE TABLE commands (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    description TEXT    NOT NULL,
    command     TEXT    NOT NULL,
    tags        TEXT    NOT NULL DEFAULT '',   -- comma-separated: "docker,network"
    created_at  TEXT    NOT NULL DEFAULT (datetime('now'))
);
```

Tags are stored as a plain comma-separated string (`"docker,network"`) for simplicity.  
The `search` query uses SQLite `LIKE` across all three text fields.

---

## Running Locally

**Prerequisites:** Rust stable, `sqlx-cli`

```bash
# install sqlx CLI
cargo install sqlx-cli --features sqlite

# create dev db + run migrations + generate .sqlx/ snapshots
make prepare

# start the API (hot reloads with cargo-watch if installed)
cargo run

# with cargo-watch
cargo watch -x run
```

The API binds to `0.0.0.0:3000`. The SQLite file is created as `vault.db` in the project root.

---

## Docker

### First-time Build Setup

sqlx validates SQL queries at **compile time**. Before building the Docker image you must generate
the `.sqlx/` offline snapshot folder on your dev machine and commit it to git:

```bash
make prepare        # creates vault.db, runs migrations, writes .sqlx/
git add .sqlx/
git commit -m "chore: update sqlx offline snapshots"
```

Re-run `make prepare` whenever you add or change a `query!` macro in `src/main.rs`.

### Makefile Reference

```bash
make prepare   # generate .sqlx/ offline snapshots (required before first build)
make build     # build Docker image  →  command-vault-api:latest
make tar       # build + save image  →  command-vault-api-latest.tar
make load      # load .tar back into Docker (use on target machine)
make up        # docker compose up -d
make down      # docker compose down
make clean     # remove image + tar file
make help      # list all targets
```

### build.sh Reference

```bash
./build.sh                    # build + tar with defaults
./build.sh --tag v1.2         # custom tag → command-vault-api:v1.2
./build.sh --image my-api     # custom image name
./build.sh --no-tar           # build only, skip tar
./build.sh --load foo.tar     # skip build, load an existing tar
```

### Packaging as a Tar

`docker save` bundles the image layers into a portable `.tar` file — useful for deploying to
a server that has no internet access or no registry.

```bash
# on your build machine
make tar
# produces: command-vault-api-latest.tar

# copy to target machine
scp command-vault-api-latest.tar user@your-server:/tmp/

# on the target machine
docker load -i /tmp/command-vault-api-latest.tar
docker compose up -d
```

---

## Database Migrations

Migrations live in `migrations/` and are applied **automatically on startup** via `sqlx::migrate!()` —
no manual CLI step needed in production.

| File                              | Description                    |
|-----------------------------------|--------------------------------|
| `0001_init.up.sql`                | creates the `commands` table   |
| `0001_init.down.sql`              | drops the `commands` table     |
| `0002_add_copy_count.up.sql`      | adds `copy_count INTEGER` column |
| `0002_add_copy_count.down.sql`    | removes `copy_count` column    |

To add a new migration:

```bash
# naming convention: NNNN_description.up.sql / .down.sql
touch migrations/0003_your_change.up.sql
touch migrations/0003_your_change.down.sql

# then re-snapshot for Docker builds
make prepare
```

---

## Environment Variables

| Variable       | Default                          | Description                        |
|----------------|----------------------------------|------------------------------------|
| `DATABASE_URL` | `sqlite:///app/data/vault.db`    | SQLite file path (set in Dockerfile) |
| `SQLX_OFFLINE` | `true` (in Docker builder stage) | use `.sqlx/` snapshots at compile time |

The database file is persisted in a Docker named volume (`vault-data`) so it survives container
restarts and image upgrades.
