.PHONY: gen lint check tidy install-buf

gen:
	buf generate

lint:
	buf lint

# Compare against main to detect breaking changes locally before pushing.
check:
	buf breaking --against "https://github.com/UTEXO-Protocol/federated-signer-proto.git#branch=main"

tidy:
	cd go-gen && go mod tidy

install-buf:
	go install github.com/bufbuild/buf/cmd/buf@latest
