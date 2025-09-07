use axum::{
    routing::{get, post, delete},
    Router, Json,
};
use serde::{Deserialize, Serialize};
use std::process::Command;

#[derive(Deserialize)]
struct CreateVmRequest {
    id: String,
}

#[derive(Serialize)]
struct VmResponse {
    message: String,
}

async fn create_vm(Json(payload): Json<CreateVmRequest>) -> Json<VmResponse> {
    let service = format!("firecracker@{}", payload.id);
    let _ = Command::new("systemctl")
        .args(["start", &service])
        .output();

    Json(VmResponse { message: format!("VM {} started", payload.id) })
}

async fn stop_vm(Json(payload): Json<CreateVmRequest>) -> Json<VmResponse> {
    let service = format!("firecracker@{}", payload.id);
    let _ = Command::new("systemctl")
        .args(["stop", &service])
        .output();

    Json(VmResponse { message: format!("VM {} stopped", payload.id) })
}

async fn health() -> &'static str {
    "OK"
}

#[tokio::main]
async fn main() {
    let app = Router::new()
        .route("/health", get(health))
        .route("/vms", post(create_vm))
        .route("/vms", delete(stop_vm));

    axum::Server::bind(&"0.0.0.0:3000".parse().unwrap())
        .serve(app.into_make_service())
        .await
        .unwrap();
}
