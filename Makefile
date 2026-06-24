.PHONY: update gen lint check tidy rust-check install-buf

update: gen tidy rust-check

gen:
	buf generate

lint:
	buf lint

# Compare against main to detect breaking changes locally before pushing.
check:
	buf breaking --against "https://github.com/UTEXO-Protocol/federated-signer-proto.git#branch=main"

tidy:
	cd go-gen ; go mod tidy

rust-check:
	cd rust-gen ; cargo check

install-buf:
	go install github.com/bufbuild/buf/cmd/buf@v1.71.0
