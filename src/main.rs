use std::{net::SocketAddr, process::exit};

use axum::{
    Json, Router,
    extract::{Path, Query, State},
    http::StatusCode,
    routing::{delete, get, post, put},
};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, sqlite::SqlitePool};
use tokio::signal;
use tower_http::cors::CorsLayer;

// ── Database model ────────────────────────────────────────────────────────────

#[derive(Debug, Serialize, FromRow)]
struct Command {
    id: i64,
    description: String,
    command: String,
    tags: String, // stored as "docker,network"
    created_at: String,
}

// ── Request bodies ────────────────────────────────────────────────────────────

#[derive(Debug, Deserialize)]
struct CreateCommand {
    description: String,
    command: String,
    tags: Option<String>,
}

#[derive(Debug, Deserialize)]
struct UpdateCommand {
    description: Option<String>,
    command: Option<String>,
    tags: Option<String>,
}

#[derive(Debug, Deserialize)]
struct SearchParams {
    search: Option<String>,
}

// ── Handlers ──────────────────────────────────────────────────────────────────

// GET /commands  or  GET /commands?search=docker
async fn list_commands(
    State(pool): State<SqlitePool>,
    Query(params): Query<SearchParams>,
) -> Result<Json<Vec<Command>>, StatusCode> {
    let rows = match params.search.as_deref() {
        Some(q) => {
            let like = format!("%{}%", q);
            sqlx::query_as!(
                Command,
                "SELECT id, description, command, tags, created_at
                 FROM commands
                 WHERE description LIKE ?1 OR command LIKE ?1 OR tags LIKE ?1
                 ORDER BY id DESC",
                like
            )
            .fetch_all(&pool)
            .await
        }
        None => {
            sqlx::query_as!(
                Command,
                "SELECT id, description, command, tags, created_at
                 FROM commands ORDER BY id DESC"
            )
            .fetch_all(&pool)
            .await
        }
    };

    rows.map(Json)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)
}

// POST /commands
async fn create_command(
    State(pool): State<SqlitePool>,
    Json(body): Json<CreateCommand>,
) -> Result<(StatusCode, Json<Command>), StatusCode> {
    let tags = body.tags.unwrap_or_default();

    let row = sqlx::query_as!(
        Command,
        "INSERT INTO commands (description, command, tags)
         VALUES (?1, ?2, ?3)
         RETURNING id, description, command, tags, created_at",
        body.description,
        body.command,
        tags
    )
    .fetch_one(&pool)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    Ok((StatusCode::CREATED, Json(row)))
}

// PUT /commands/:id
async fn update_command(
    State(pool): State<SqlitePool>,
    Path(id): Path<i64>,
    Json(body): Json<UpdateCommand>,
) -> Result<Json<Command>, StatusCode> {
    // fetch existing first so we can merge fields
    let existing = sqlx::query_as!(
        Command,
        "SELECT id, description, command, tags, created_at FROM commands WHERE id = ?1",
        id
    )
    .fetch_optional(&pool)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?
    .ok_or(StatusCode::NOT_FOUND)?;

    let description = body.description.unwrap_or(existing.description);
    let command = body.command.unwrap_or(existing.command);
    let tags = body.tags.unwrap_or(existing.tags);

    let row = sqlx::query_as!(
        Command,
        "UPDATE commands SET description = ?1, command = ?2, tags = ?3
         WHERE id = ?4
         RETURNING id, description, command, tags, created_at",
        description,
        command,
        tags,
        id
    )
    .fetch_one(&pool)
    .await
    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    Ok(Json(row))
}

// DELETE /commands/:id
async fn delete_command(State(pool): State<SqlitePool>, Path(id): Path<i64>) -> StatusCode {
    let result = sqlx::query!("DELETE FROM commands WHERE id = ?1", id)
        .execute(&pool)
        .await;

    match result {
        Ok(r) if r.rows_affected() > 0 => StatusCode::NO_CONTENT,
        Ok(_) => StatusCode::NOT_FOUND,
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR,
    }
}

// ── Main ──────────────────────────────────────────────────────────────────────

#[tokio::main]
async fn main() {
    let _ = dotenvy::dotenv();

    let db_url = std::env::var("DATABASE_URL").unwrap_or_else(|e| {
        println!(
            "DATABASE_URL env var not set (e.g. postgres://user:pass@host/db). \
         Set it in .env or your shell environment. {}",
            e
        );
        exit(1);
    });
    // create DB file if it doesn't exist
    let pool = SqlitePool::connect(&db_url)
        .await
        .expect("failed to open database");

    // run all pending migrations automatically on startup
    sqlx::migrate!("./migrations")
        .run(&pool)
        .await
        .expect("migrations failed");

    let app = Router::new()
        .route("/commands", get(list_commands))
        .route("/commands", post(create_command))
        .route("/commands/{id}", put(update_command))
        .route("/commands/{id}", delete(delete_command))
        .layer(CorsLayer::permissive()) // allow Vue dev server on :5173
        .with_state(pool);

    //let addr = SocketAddr::from(([0, 0, 0, 0], 3000));

    let listener = tokio::net::TcpListener::bind("0.0.0.0:3000").await.unwrap();
    println!("API running on http://localhost:3000");
    axum::serve(listener, app.into_make_service())
        .with_graceful_shutdown(shutdown_signal())
        .await
        .unwrap();
    //axum::serve(listener, app).await.unwrap();
}

async fn shutdown_signal() {
    let ctrl_c = async {
        signal::ctrl_c()
            .await
            .expect("failed to install Ctrl+C handler");
    };

    #[cfg(unix)]
    let terminate = async {
        signal::unix::signal(signal::unix::SignalKind::terminate())
            .expect("failed to install signal handler")
            .recv()
            .await;
    };

    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }

    println!("signal received, starting graceful shutdown");
}
