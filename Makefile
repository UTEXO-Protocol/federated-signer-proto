.PHONY: clean update gen lint check tidy rust-check install-buf

update: gen tidy rust-check

clean:
	find go-gen -mindepth 1 ! -name 'go.mod' ! -name 'go.sum' -delete
	rm -rf rust-gen/src

gen: clean
	buf generate
	@for dir in rust-gen/src/*/; do \
		pkg=$$(basename "$$dir"); \
		printf 'include!("%s.rs");\n' "$$pkg" > "$${dir}mod.rs"; \
	done
	@{ \
		for dir in rust-gen/src/*/; do \
			pkg=$$(basename "$$dir"); \
			printf 'pub mod %s;\n' "$$pkg"; \
		done; \
	} > rust-gen/src/lib.rs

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
