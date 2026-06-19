# federated-signer-proto

Source-of-truth repository for all Protobuf contracts in the **UTEXO Federated Signer** system.
Contains `.proto` source files and checked-in generated code for Go, Rust.

## Architecture

The system is a federated M-of-N signing service. Requests flow through a chain of services, each communicating via gRPC over the contracts defined here:

```
Bridge
  │  bridge-orchestrator.proto  (Go → Go)
  ▼
Orchestrator
  │  orchestrator-listener.proto         (Go → Go, fan-out to N Listeners)
  │  orchestrator-listener-health.proto  (health check, same port)
  ▼
Listener / Signer Node
  │  listener-enclave.proto  (Go → Rust, proxied via Parent Adapter + vsock)
  ▼
Enclave
```

`enriched/enriched-payload.proto` is message-only (no gRPC). The Listener serializes enriched validation data into `SignRequest.data`; the Enclave dispatches on `network_id` + `data_type` to determine which payload type to deserialize.

## Proto files

| File | Service | Caller → Callee |
|---|---|---|
| `signer/signer.proto` | shared messages — `SignRequest`, `Signature`, `PublicKeyRequest/Response` | imported by all other protos |
| `bridge-orchestrator.proto` | `FederatedSigner` | Bridge → Orchestrator |
| `orchestrator-listener.proto` | `FederatedSignerNode` | Orchestrator → Listener |
| `orchestrator-listener-health.proto` | `ListenerHealth` | Orchestrator → Listener (health) |
| `listener-enclave.proto` | `EnclaveService` | Listener → Enclave (via Parent Adapter) |
| `enriched/enriched-payload.proto` | messages only (`EnrichedPsbtPayload`, `EnrichedEvmPayload`) | packed into `SignRequest.data` |

## Versioning

A new Git tag is created automatically on every merge to `main` that touches `proto/`.

| Change | Bump | Notes |
|---|---|---|
| New optional field | **patch** | backward-compatible; old consumers ignore it |
| New RPC or new message | **minor** | backward-compatible; old consumers don't call it |
| Rename, remove, or change field type/number | **major** | `buf breaking` **blocks** this on every PR |

A major bump requires a manual process: coordinate the breaking change with all consumers, land the consumer updates, then merge the proto change. `buf breaking` in CI prevents accidental breakage on any PR.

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
    signerpb     "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/signer"
    orchestpb    "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/bridge-orchestrator"
    listenerpb   "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/orchestrator-listener"
    healthpb     "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/orchestrator-listener-health"
    enclavepb    "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/listenerenclave"
    enrichedpb   "github.com/UTEXO-Protocol/federated-signer-proto/go-gen/enriched"
)
```

### Rust (planned)

Generated Prost/Tonic code will live in `rust-gen/`. Uncomment the Rust plugins in `buf.gen.yaml` when ready.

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
4. `make gen` — regenerate `go-gen/`.
5. Commit **both** the proto change and the regenerated code in a **single commit**.

```sh
git add proto/ go-gen/
git commit -m "feat: add Foo RPC to FederatedSignerNode"
```

CI will reject PRs where `go-gen/` is out of sync with `proto/`.

### First-time / dependency update

After cloning or after adding new proto dependencies:

```sh
make tidy   # runs go mod tidy inside go-gen/
git add go-gen/go.mod go-gen/go.sum
git commit -m "chore: update go-gen dependencies"
```

### Makefile targets

| Target | Description |
|---|---|
| `make gen` | Regenerate all code from protos |
| `make lint` | Lint proto files with `buf lint` |
| `make check` | Check for breaking changes against `main` |
| `make tidy` | Run `go mod tidy` in `go-gen/` |
| `make install-buf` | Install the `buf` CLI |

## CI

Every PR runs two parallel jobs:

- **lint-and-breaking** — `buf lint` + `buf breaking` against `main`. A PR with a breaking proto change is blocked here.
- **gen-check** — regenerates code from the PR's protos and fails if `go-gen/` differs from the committed state. Ensures the developer ran `make gen` before pushing.

On every merge to `main` that touches `proto/`, a new patch tag is created automatically. Use [conventional commits](https://www.conventionalcommits.org/) to control the bump: `feat:` → minor, `feat!:` or `BREAKING CHANGE` in the footer → major.
