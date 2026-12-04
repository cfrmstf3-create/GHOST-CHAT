mod lil_lock;

use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;

use axum::{
    extract::{Path, State},
    http::{header, StatusCode},
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use chrono::Utc;
use serde::{Deserialize, Serialize};
use tracing::info;

use crate::lil_lock::ShardedLilMap;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct ChannelReadState {
    last_message_id: String,
    unread_count: u64,
    mention_count: u64,
    updated_at: String,
}

#[derive(Debug, Default)]
struct AppState {
    /// user_id -> (channel_id -> ChannelReadState)
    store: ShardedLilMap<String, HashMap<String, ChannelReadState>>,
    ack_total: AtomicU64,
    unread_total: AtomicU64,
}

#[derive(Deserialize)]
struct AckPayload {
    last_message_id: String,
}

#[derive(Deserialize)]
struct UnreadPayload {
    #[serde(default)]
    mention: bool,
}

async fn health(State(state): State<Arc<AppState>>) -> impl IntoResponse {
    Json(serde_json::json!({
        "status": "ok",
        "service": "ghost-read-states",
        "language": "rust",
        "lock": "lil-sharded-rwlock",
        "tracked_users": state.store.total_len(),
    }))
}

async fn metrics(State(state): State<Arc<AppState>>) -> impl IntoResponse {
    let users = state.store.total_len();
    let acks = state.ack_total.load(Ordering::Relaxed);
    let unreads = state.unread_total.load(Ordering::Relaxed);
    let (acquires, spins) = state.store.lock_metrics();

    let body = format!(
        "# HELP ghost_rust_read_states_users Tracked users in zero-GC Rust Read-States.\n\
         # TYPE ghost_rust_read_states_users gauge\n\
         ghost_rust_read_states_users {users}\n\
         # HELP ghost_rust_read_states_acks_total Total ACK operations.\n\
         # TYPE ghost_rust_read_states_acks_total counter\n\
         ghost_rust_read_states_acks_total {acks}\n\
         # HELP ghost_rust_read_states_unreads_total Total unread increments.\n\
         # TYPE ghost_rust_read_states_unreads_total counter\n\
         ghost_rust_read_states_unreads_total {unreads}\n\
         # HELP ghost_rust_lil_lock_acquires_total Total lil lock acquisitions.\n\
         # TYPE ghost_rust_lil_lock_acquires_total counter\n\
         ghost_rust_lil_lock_acquires_total {acquires}\n\
         # HELP ghost_rust_lil_lock_spins_total Total lil lock spin retries.\n\
         # TYPE ghost_rust_lil_lock_spins_total counter\n\
         ghost_rust_lil_lock_spins_total {spins}\n"
    );

    (
        [(
            header::CONTENT_TYPE,
            "text/plain; version=0.0.4; charset=utf-8",
        )],
        body,
    )
}

async fn get_user_read_states(
    State(state): State<Arc<AppState>>,
    Path(user_id): Path<String>,
) -> impl IntoResponse {
    let states = state.store.get_cloned(&user_id).unwrap_or_default();
    Json(serde_json::json!({
        "user_id": user_id,
        "states": states,
    }))
}

async fn ack_channel(
    State(state): State<Arc<AppState>>,
    Path((user_id, channel_id)): Path<(String, String)>,
    Json(payload): Json<AckPayload>,
) -> impl IntoResponse {
    state.ack_total.fetch_add(1, Ordering::Relaxed);
    let updated = state.store.upsert_with(user_id, |channels| {
        let entry = channels.entry(channel_id).or_default();
        entry.last_message_id = payload.last_message_id;
        entry.unread_count = 0;
        entry.mention_count = 0;
        entry.updated_at = Utc::now().to_rfc3339();
        entry.clone()
    });
    (StatusCode::OK, Json(updated))
}

async fn increment_unread(
    State(state): State<Arc<AppState>>,
    Path((user_id, channel_id)): Path<(String, String)>,
    Json(payload): Json<UnreadPayload>,
) -> impl IntoResponse {
    state.unread_total.fetch_add(1, Ordering::Relaxed);
    let updated = state.store.upsert_with(user_id, |channels| {
        let entry = channels.entry(channel_id).or_default();
        entry.unread_count = entry.unread_count.saturating_add(1);
        if payload.mention {
            entry.mention_count = entry.mention_count.saturating_add(1);
        }
        entry.updated_at = Utc::now().to_rfc3339();
        entry.clone()
    });
    (StatusCode::OK, Json(updated))
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt::init();

    let state = Arc::new(AppState {
        store: ShardedLilMap::with_shards(64),
        ack_total: AtomicU64::new(0),
        unread_total: AtomicU64::new(0),
    });

    let app = Router::new()
        .route("/health", get(health))
        .route("/metrics", get(metrics))
        .route("/v1/read-states/:user_id", get(get_user_read_states))
        .route(
            "/v1/read-states/:user_id/:channel_id/ack",
            post(ack_channel),
        )
        .route(
            "/v1/read-states/:user_id/:channel_id/unread",
            post(increment_unread),
        )
        .with_state(state);

    let port: u16 = std::env::var("PORT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(4100);
    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    info!("🦀 Ghost Chat Rust Read-States (lil-lock) listening on {addr}");

    let listener = tokio::net::TcpListener::bind(addr).await.unwrap();
    axum::serve(listener, app).await.unwrap();
}
