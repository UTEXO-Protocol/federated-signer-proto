# federated-signer-proto

Source-of-truth repository for all Protobuf contracts in the **UTEXO Federated Signer** system.
Contains `.proto` source files and checked-in generated code for Go and Rust.

## Architecture

The system is a federated M-of-N signing service. Requests flow through a chain of services, each communicating via gRPC over the contracts defined here:

```
Bridge
  │  orchestrator/orchestrator.proto  (Go → Go)
  ▼
Orchestrator
  │  listener/listener.proto  (Go → Go, fan-out to N Listeners)
  │  listener/health.proto    (health check, same port)
  ▼
Listener / Signer Node
  │  enclave/enclave.proto  (Go → Rust, proxied via Parent Adapter + vsock)
  ▼
Enclave (AWS Nitro TEE, vsock:5000)
```

`enriched/payload.proto` is message-only (no gRPC). The Listener serializes enriched validation data into `SignRequest.data`; the Enclave dispatches on `network_id` + `data_type` to determine which payload type to deserialize.

## Proto files

| File | Package | Service | Caller → Callee |
|---|---|---|---|
| `signer/signer.proto` | `signer` | — (shared types) | imported by all service protos |
| `orchestrator/orchestrator.proto` | `orchestrator` | `FederatedSigner` | Bridge → Orchestrator |
| `listener/listener.proto` | `listener` | `FederatedSignerNode` | Orchestrator → Listener |
| `listener/health.proto` | `listener` | `ListenerHealth` | Orchestrator → Listener (health) |
| `enclave/enclave.proto` | `enclave` | `EnclaveService` | Listener → Enclave (via Parent Adapter) |
| `enriched/payload.proto` | `enriched` | — (messages only) | packed into `SignRequest.data` |

### Shared types (`signer/signer.proto`)

All three service protos (`orchestrator`, `listener`, `enclave`) reuse these types:

| Type | Description |
|---|---|
| `SignRequest` | `network_id`, `data_type`, `data` bytes, optional `inputs` + `algorithm` |
| `Signature` | `network_id` + raw `signature` bytes |
| `PublicKeyRequest` / `PublicKeyResponse` | HD-derived public key lookup by network + data type |
| `DataType` enum | `TRANSACTION`, `SWAP`, `COMMISSION`, `SIGNATURE`, `UNSPENDABLE`, `OWNER_MULTIPLE_SIGNATURE`, `EVM_GAS_TX` |

### Enriched payloads (`enriched/payload.proto`)

Serialized into `SignRequest.data` by the Listener and deserialized by the Enclave:

| Message | Direction | Description |
|---|---|---|
| `SignPsbtBootstrap` | Orchestrator → Listener | Minimal routing data before enrichment |
| `SignEvmBootstrap` | Orchestrator → Listener | EVM routing data before enrichment |
| `EnrichedPsbtPayload` | Listener → Enclave | Full PSBT signing context (EVM event + PSBT + RGB consignment) |
| `EnrichedEvmPayload` | Listener → Enclave | Full EVM signing context (call data + RGB proof + Merkle proofs) |
| `MerkleProofEntry` | inside `EnrichedEvmPayload` | SPV proof for a Bitcoin tx (txid + block height + Merkle path) |

## Versioning

A new Git tag is created automatically on every merge to `main` that touches `proto/`.

| Change | Bump | Notes |
|---|---|---|
| New optional field | **patch** | backward-compatible; old consumers ignore it |
| New RPC or new message | **minor** | backward-compatible; old consumers don't call it |
| Rename, remove, or change field type/number | **major** | `buf breaking` **blocks** this on every PR |

A major bump requires a manual process: coordinate the breaking change with all consumers, land the consumer updates, then merge. `buf breaking` in CI prevents accidental breakage.

## Usage

### Go

```sh
go get github.com/UTEXO-Protocol/federated-signer-proto/go-gen@latest
# or pin a version:
go get github.com/UTEXO-Protocol/federated-signer-proto/go-gen@v0.3.1
```

Import paths:

```go
import (
    signerpb "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/signer"
    orchestpb "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/orchestrator"
    listenerpb "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/listener"
    healthpb "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/listener/health"
    enclavepb "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/enclave"
    enrichedpb "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/enriched"
)
```

### Rust

Add to your `Cargo.toml`:

```toml
[dependencies]
federated-signer-proto = { git = "https://github.com/UTEXO-Protocol/federated-signer-proto", tag = "v0.3.1" }
```

> **Note:** the crate lives in the `rust-gen/` subdirectory. Cargo resolves it via the workspace `Cargo.toml` at the repo root.

Required dependencies in the consuming crate:

```toml
prost = "0.14"
prost-types = "0.14"
tonic = { version = "0.14", features = ["codegen", "channel", "server"] }
tonic-prost = "0.14"
```

Import paths:

```rust
use federated_signer_proto::signer::{SignRequest, Signature, DataType};
use federated_signer_proto::orchestrator::federated_signer_client::FederatedSignerClient;
use federated_signer_proto::listener::federated_signer_node_client::FederatedSignerNodeClient;
use federated_signer_proto::enclave::enclave_service_client::EnclaveServiceClient;
use federated_signer_proto::enriched::{EnrichedPsbtPayload, EnrichedEvmPayload};
```

## Dev usage

### Prerequisites

```sh
# Install buf CLI (no other plugins needed — buf fetches protoc-gen-go remotely)
go install github.com/bufbuild/buf/cmd/buf@latest
# or via Homebrew:
brew install bufbuild/buf/buf
```

### Workflow

1. Edit files under `proto/`.
2. `make lint` — catch style violations early.
3. `make check` — detect breaking changes against `main` before you push.
4. `make gen` — regenerate `go-gen/` and `rust-gen/src/`.
5. Commit **both** the proto change and the regenerated code in a **single commit**.

```sh
git add proto/ go-gen/ rust-gen/src/
git commit -m "feat: add Foo RPC to FederatedSignerNode"
```

CI will reject PRs where `go-gen/` or `rust-gen/src/` are out of sync with `proto/`.

> **Note:** `rust-gen/src/{package}/mod.rs` files are hand-written module wrappers — they are not produced by `buf generate` and must not be deleted.

### First-time / dependency update

After cloning or after adding new proto dependencies:

```sh
cd go-gen && go mod tidy
git add go-gen/go.mod go-gen/go.sum
git commit -m "chore: update go-gen dependencies"
```

### Makefile targets

| Target | Description |
|---|---|
| `make gen` | Regenerate all code from protos (Go + Rust) |
| `make lint` | Lint proto files with `buf lint` |
| `make check` | Check for breaking changes against `main` |
| `make tidy` | Run `go mod tidy` in `go-gen/` |
| `make rust-check` | Verify `rust-gen/` compiles with `cargo check` |
| `make install-buf` | Install the `buf` CLI |

## CI

Every PR runs two parallel jobs:

- **lint-and-breaking** — `buf lint` + `buf breaking` against `main`. A PR with a breaking proto change is blocked here.
- **gen-check** — regenerates code from the PR's protos and fails if `go-gen/` or `rust-gen/src/` differ from the committed state. Also verifies `go mod tidy` was applied and that `rust-gen/` compiles with `cargo check`.

On every merge to `main` that touches `proto/`, a new patch tag is created automatically. Use [conventional commits](https://www.conventionalcommits.org/) to control the bump: `feat:` → minor, `feat!:` or `BREAKING CHANGE` in the footer → major.
