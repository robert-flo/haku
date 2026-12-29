# ═══════════════════════════════════════════════════════════════
# 🐳 DOCKER — Privileged Arch systemd sandbox for the dotfiles e2e
# ═══════════════════════════════════════════════════════════════
# 🎯 Purpose: Build, run, verify, and remove the dotfiles sandbox image.
#
# 📎 Targets:
#    docker-build       Build the local Arch systemd image.
#    docker-run         Boot the sandbox and open a tester shell for trials.
#    docker-test        Run the dotfiles end-to-end checks in a fresh container.
#    docker-clean       Remove the managed local image.
#    docker-clean-all   Remove all local haku test images.

DOCKER_IMAGE ?= haku-dotfiles:local
DOCKERFILE ?= Dockerfile
DOCKER_TEST_IMAGES := haku-dotfiles:local
DOCKER_CONTAINER ?= haku-dotfiles-sandbox
DOCKER_TEST_USER ?= tester

# systemd needs a writable cgroup hierarchy and enough privileges for unit
# startup inside the sandbox. The container is ephemeral and is not mounted
# onto the host home directory.
#
# PID 1 is systemd (not the installer). docker-run starts the container
# detached, waits until systemd is up, applies the managed files so the
# result can be inspected, then drops into a tester shell. Leaving the shell
# removes the container. The run_ stages (duos, sudoers, bootstrap, forkhub,
# stack) are run by hand inside that shell — a full chezmoi apply mutates the
# sandbox for real, which is what it is for.
#
# Interactive docker exec / shell teardown often returns 130 (SIGINT). That is
# a normal end of the trial, not a Make failure — docker-run always cleans up
# and exits 0 after the inspection shell.
#
# HAKU_SKIP_FORK_SYNC=1 is set on the container so a full chezmoi apply inside
# skips the forkhub sync-upstream: the trial must never write to real forks.
DOCKER_RUN_FLAGS := --privileged --cgroupns=host --volume /sys/fs/cgroup:/sys/fs/cgroup:rw \
	--env HAKU_SKIP_FORK_SYNC=1
DOCKER_READY_TIMEOUT ?= 30

.PHONY: help-docker docker-build docker-run docker-test docker-clean docker-clean-all

# ═══════════════════════════════════════════════════════════════
# 🐳 HELP-DOCKER - Show the Docker target catalog
# ═══════════════════════════════════════════════════════════════
# ──── Help: Lists the safe build, run, verify, and cleanup actions. ────
help-docker: ## Show Docker targets
	@printf "\n"
	@printf "$(CYAN)🐳 Docker targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make docker-build          Build the local Arch systemd image\n"
	@printf "  make docker-run            Boot the sandbox and open a tester shell\n"
	@printf "  make docker-test           Run the dotfiles end-to-end checks in a fresh container\n"
	@printf "  make docker-clean          Remove the managed local image\n"
	@printf "  make docker-clean-all      Remove all local haku test images\n"
	@printf "\n$(GREEN)  ✓ done$(NC)\n"
	@printf "\n$(YELLOW)📋 Quick Actions:$(NC)\n"
	@printf "$(DIM)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  • build the image: $(BLUE)make docker-build$(NC)\n"
	@printf "  • run the end-to-end checks: $(BLUE)make docker-test$(NC)\n\n"

# ═══════════════════════════════════════════════════════════════
# 🐳 DOCKER-BUILD - Build the sandbox image
# ═══════════════════════════════════════════════════════════════
# ──── Build: Refuses to proceed when Docker is not installed. ────
docker-build: ## Build the local Docker image
	@command -v docker > /dev/null || { printf "$(RED)Docker is not installed$(NC)\n"; exit 1; }
	@docker build --file "$(DOCKERFILE)" --tag "$(DOCKER_IMAGE)" .

# ═══════════════════════════════════════════════════════════════
# 🐳 DOCKER-TEST - Deterministic end-to-end checks
# ═══════════════════════════════════════════════════════════════
# ──── Test: Overrides the systemd CMD, so no privileged boot is needed. ────
docker-test: ## Run the dotfiles end-to-end checks in a fresh container
	@command -v docker > /dev/null || { printf "$(RED)Docker is not installed$(NC)\n"; exit 1; }
	@$(MAKE) --no-print-directory docker-build
	@printf "\n"
	@printf "$(CYAN)🐳 dotfiles · end-to-end checks$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  $(DIM)Throwaway container — nothing created inside survives.$(NC)\n"
	@printf "\n"
	@docker run --rm \
	  --user "$(DOCKER_TEST_USER)" \
	  --env HOME="/home/$(DOCKER_TEST_USER)" \
	  --env HAKU_SKIP_FORK_SYNC=1 \
	  --workdir /opt/haku \
	  "$(DOCKER_IMAGE)" \
	  bash /opt/haku/tests/docker/e2e.sh
	@printf "\n"
	@printf "  $(GREEN)✓$(NC) End-to-end checks passed. Host unchanged.\n"
	@printf "\n"

# ═══════════════════════════════════════════════════════════════
# 🐳 DOCKER-RUN - Interactive systemd sandbox
# ═══════════════════════════════════════════════════════════════
# ──── Run: Full chezmoi apply trial, by hand, in a throwaway machine. ────
docker-run: ## Boot the sandbox and open a tester shell for the full apply
	@command -v docker > /dev/null || { printf "$(RED)Docker is not installed$(NC)\n"; exit 1; }
	@$(MAKE) --no-print-directory docker-build
	@if docker container inspect "$(DOCKER_CONTAINER)" > /dev/null 2>&1; then \
		printf "$(YELLOW)Removing leftover sandbox container: $(DOCKER_CONTAINER)$(NC)\n"; \
		docker rm -f "$(DOCKER_CONTAINER)" > /dev/null; \
	fi
	@printf "\n"
	@printf "$(CYAN)🐳 dotfiles · ephemeral Docker trial$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  $(DIM)Isolated throwaway container — your host stays untouched.$(NC)\n"
	@printf "  $(DIM)Nothing created inside survives when this session ends.$(NC)\n"
	@printf "\n"
	@printf "  $(BLUE)▸$(NC) Booting systemd sandbox...\n"
	@docker run -d --name "$(DOCKER_CONTAINER)" $(DOCKER_RUN_FLAGS) "$(DOCKER_IMAGE)" > /dev/null
	@ready=0; \
	i=0; \
	while [ "$$i" -lt "$(DOCKER_READY_TIMEOUT)" ]; do \
		if ! docker container inspect "$(DOCKER_CONTAINER)" > /dev/null 2>&1; then \
			printf "$(RED)Sandbox container exited before systemd became ready$(NC)\n"; \
			docker logs "$(DOCKER_CONTAINER)" 2>/dev/null || true; \
			docker rm -f "$(DOCKER_CONTAINER)" > /dev/null 2>&1 || true; \
			exit 1; \
		fi; \
		state=$$(docker exec "$(DOCKER_CONTAINER)" systemctl is-system-running 2>/dev/null || true); \
		case $$state in \
			running|degraded|starting) \
				if [ "$$state" = running ] || [ "$$state" = degraded ]; then \
					ready=1; \
					break; \
				fi; \
				;; \
		esac; \
		i=$$((i + 1)); \
		sleep 1; \
	done; \
	if [ "$$ready" -ne 1 ]; then \
		printf "$(RED)Timed out waiting for systemd inside the sandbox$(NC)\n"; \
		docker logs "$(DOCKER_CONTAINER)" 2>/dev/null || true; \
		docker rm -f "$(DOCKER_CONTAINER)" > /dev/null 2>&1 || true; \
		exit 1; \
	fi
	@printf "  $(GREEN)✓$(NC) Sandbox is live\n"
	@printf "  $(BLUE)▸$(NC) Applying the managed files first (run_ scripts skipped)...\n"
	@printf "\n"
	@docker exec --user "$(DOCKER_TEST_USER)" --env HOME="/home/$(DOCKER_TEST_USER)" \
	  --workdir /opt/haku "$(DOCKER_CONTAINER)" \
	  chezmoi --source /opt/haku \
	    --config "/home/$(DOCKER_TEST_USER)/.config/chezmoi/haku.toml" \
	    --persistent-state "/home/$(DOCKER_TEST_USER)/.config/chezmoi/haku-state.boltdb" \
	    apply --force --exclude scripts || true
	@printf "\n"
	@printf "$(YELLOW)  Sandbox shell as $(DOCKER_TEST_USER). The real trial is yours:$(NC)\n"
	@printf "$(YELLOW)    chezmoi --source /opt/haku apply --force$(NC)\n"
	@printf "$(YELLOW)  Type exit — the container is destroyed and the host is unchanged.$(NC)\n"
	@printf "\n"
	@trap 'docker rm -f "$(DOCKER_CONTAINER)" > /dev/null 2>&1 || true' EXIT; \
		docker exec -it --user "$(DOCKER_TEST_USER)" --env HOME="/home/$(DOCKER_TEST_USER)" \
		  --workdir /opt/haku "$(DOCKER_CONTAINER)" /bin/bash || true; \
		docker rm -f "$(DOCKER_CONTAINER)" > /dev/null 2>&1 || true; \
		trap - EXIT; \
		printf "\n"; \
		printf "  $(GREEN)✓$(NC) Ephemeral sandbox removed. Host unchanged.\n"; \
		printf "\n"; \
		exit 0

# ═══════════════════════════════════════════════════════════════
# 🐳 DOCKER-CLEAN - Remove the managed image
# ═══════════════════════════════════════════════════════════════
# ──── Clean: Only images listed in DOCKER_TEST_IMAGES may be removed. ────
docker-clean: ## Remove the local Docker image
	@command -v docker > /dev/null || { printf "$(RED)Docker is not installed$(NC)\n"; exit 1; }
	@case " $(DOCKER_TEST_IMAGES) " in \
		*" $(DOCKER_IMAGE) "*) ;; \
		*) printf "$(RED)Refusing to remove unmanaged Docker image: $(DOCKER_IMAGE)$(NC)\n"; exit 1;; \
	esac
	@if docker container inspect "$(DOCKER_CONTAINER)" > /dev/null 2>&1; then \
		docker rm -f "$(DOCKER_CONTAINER)" > /dev/null; \
	fi
	@if docker image inspect "$(DOCKER_IMAGE)" > /dev/null 2>&1; then \
		docker image rm "$(DOCKER_IMAGE)"; \
	else \
		printf "$(GREEN)No local Docker image to remove$(NC)\n"; \
	fi

docker-clean-all: ## Remove all local Docker test images
	@command -v docker > /dev/null || { printf "$(RED)Docker is not installed$(NC)\n"; exit 1; }
	@if docker container inspect "$(DOCKER_CONTAINER)" > /dev/null 2>&1; then \
		docker rm -f "$(DOCKER_CONTAINER)" > /dev/null; \
	fi
	@for image in $(DOCKER_TEST_IMAGES); do \
		if docker image inspect "$$image" > /dev/null 2>&1; then \
			docker image rm "$$image"; \
		else \
			printf "$(GREEN)No local Docker image to remove: $$image$(NC)\n"; \
		fi; \
	done
