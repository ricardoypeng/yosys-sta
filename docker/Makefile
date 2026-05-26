# Docker build targets for yosys-sta
# Included by the root Makefile — modify here to keep Docker changes isolated.

DOCKER_ARCH = $(shell uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')
DOCKER_IMAGE = yosys-sta:$(DOCKER_ARCH)
DOCKER_TIMING_RPT = $(RESULT_DIR)/.docker-sta

# Translate host paths to container paths: $(PROJ_PATH)/... → /opt/...
docker_SDC_FILE = $(subst $(PROJ_PATH),/opt,$(SDC_FILE))
docker_RTL_FILES = $(subst $(PROJ_PATH),/opt,$(RTL_FILES))

docker-sta: $(DOCKER_TIMING_RPT)
$(DOCKER_TIMING_RPT): $(RTL_FILES) $(SCRIPT_DIR)/yosys.tcl $(SCRIPT_DIR)/sta.tcl $(SDC_FILE)
	mkdir -p $(@D)
	docker run --rm \
		-v $(RESULT_DIR):/opt/result \
		-e DESIGN=$(DESIGN) \
		-e SDC_FILE=$(docker_SDC_FILE) \
		-e RTL_FILES="$(docker_RTL_FILES)" \
		-e CLK_FREQ_MHZ=$(CLK_FREQ_MHZ) \
		-e CLK_PORT_NAME=$(CLK_PORT_NAME) \
		-e PDK=$(PDK) \
		$(DOCKER_IMAGE) syn sta O=/opt/result
	touch $@

docker:
	bash docker/docker-build.sh

docker-clean:
	-rm -f $(PROJ_PATH)/docker/.env
	-rm -f $(PROJ_PATH)/docker/oss-cad-suite-linux-*.tgz
	-docker rmi $(DOCKER_IMAGE) 2>/dev/null; true
	-docker builder prune --force
	-if [ -d "$(PROJ_PATH)/iEDA" ]; then \
		cd $(PROJ_PATH) && git submodule deinit -f iEDA 2>/dev/null; \
	fi
	-find $(PROJ_PATH) -name ".docker-sta" -delete

# Release BuildKit memory after docker build.
# Safe: only removes cache not referenced by any image.
# Skip by setting DOCKER_NO_PRUNE=1.
docker-prune:
	docker builder prune --force
	@echo "BuildKit cache after prune:"
	docker buildx du --builder default

.PHONY: docker-sta docker docker-clean docker-prune
