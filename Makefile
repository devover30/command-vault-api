# ── Config ────────────────────────────────────────────────────────────────────
IMAGE   := command-vault-api
TAG     := latest
FULL    := $(IMAGE):$(TAG)
TAR     := $(IMAGE)-$(TAG).tar

# ── Targets ───────────────────────────────────────────────────────────────────
.PHONY: build tar load up down clean help

## prepare — snapshot sqlx queries for offline Docker builds (run once after changing queries)
prepare:
	DATABASE_URL="sqlite://vault.db?mode=rwc" sqlx database create
	DATABASE_URL="sqlite://vault.db?mode=rwc" sqlx migrate run
	DATABASE_URL="sqlite://vault.db?mode=rwc" cargo sqlx prepare
	@echo ">>> .sqlx/ updated — commit it to git"


## build   — build the Docker image
build:
	@echo ">>> Building $(FULL) ..."
	docker build -t $(FULL) .
	@echo ">>> Done: $(FULL)"

build-pi:
	@echo ">>> Building $(IMAGE)-pi:$(TAG) ..."
	docker build --platform linux/arm64 -t $(IMAGE)-pi:$(TAG) .
	@echo ">>> DONE $(IMAGE)-pi:$(TAG)"

## tar     — save the image to a .tar file
tar: build
	@echo ">>> Packaging $(FULL) → $(TAR) ..."
	docker save -o $(TAR) $(FULL)
	@echo ">>> Saved: $(TAR)  ($$(du -sh $(TAR) | cut -f1))"

## load    — load the .tar back into Docker (on another machine)
load:
	@echo ">>> Loading $(TAR) into Docker ..."
	docker load -i $(TAR)
	@echo ">>> Loaded: $(FULL)"

## up      — start the stack with docker compose
up:
	docker compose up -d

## down    — stop the stack
down:
	docker compose down

## clean   — remove image and tar
clean:
	-docker rmi $(FULL) 2>/dev/null
	-rm -f $(TAR)
	@echo ">>> Cleaned."

## help    — list all targets
help:
	@grep -E '^##' Makefile | sed 's/## /  /'
