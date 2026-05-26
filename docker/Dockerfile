# yosys-sta: ASIC synthesis + STA + power analysis
# Multi-arch: linux/amd64, linux/arm64

# ============================================================
# Stage 0: Common runtime base
# ============================================================
ARG DOCKER_MIRROR=docker.io
FROM ${DOCKER_MIRROR}/library/ubuntu:22.04 AS common-runtime

# Prevent interactive prompts during package installs
ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Asia/Shanghai

ARG APT_MIRROR
ARG HTTP_PROXY
ARG HTTPS_PROXY
# Replace apt sources with mirror if configured
RUN if [ -n "${APT_MIRROR}" ]; then \
        sed -i "s|http://archive.ubuntu.com|http://${APT_MIRROR}|g; s|http://security.ubuntu.com|http://${APT_MIRROR}|g; s|http://ports.ubuntu.com|http://${APT_MIRROR}|g" /etc/apt/sources.list; \
    fi

RUN apt-get update && apt-get install -y --no-install-recommends \
    tzdata \
    libunwind-dev liblzma-dev make ca-certificates wget curl git bzip2 libgomp1 libgoogle-glog0v5 libtbb12 \
    && rm -rf /var/lib/apt/lists/*

RUN ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime && \
    echo "Asia/Shanghai" > /etc/timezone

# Configure git proxy if HTTP_PROXY is set
RUN if [ -n "${HTTP_PROXY}" ]; then \
        git config --global http.proxy "${HTTP_PROXY}" && \
        git config --global https.proxy "${HTTPS_PROXY:-${HTTP_PROXY}}"; \
    fi

# ============================================================
# Stage 1: Yosys from OSS-CAD-Suite
# ============================================================
FROM common-runtime AS stage-yosys

# Copy local tarball (created via hard link before build)
COPY oss-cad-suite.tgz /tmp/oss-cad-suite.tgz

RUN mkdir -p /opt/oss-cad-suite && \
    tar xzf /tmp/oss-cad-suite.tgz --strip-components=1 -C /opt/oss-cad-suite && \
    rm /tmp/oss-cad-suite.tgz && \
    # Keep only yosys-related binaries in libexec
    find /opt/oss-cad-suite/libexec -type f ! -name 'yosys*' -delete && \
    find /opt/oss-cad-suite/libexec -type l ! -lname 'yosys*' -delete 2>/dev/null || true && \
    # Keep only needed shared libs for yosys
    cd /opt/oss-cad-suite/lib && \
    find . -maxdepth 1 \( -type f -o -type l \) \
        ! -name 'ld-linux-*' \
        ! -name 'ld-*.so*' \
        ! -name 'libstdc++*' \
        ! -name 'libm.*' \
        ! -name 'libm-*' \
        ! -name 'libmvec*' \
        ! -name 'libreadline*' \
        ! -name 'libffi*' \
        ! -name 'libz.*' \
        ! -name 'libz-*' \
        ! -name 'libtcl*' \
        ! -name 'libtclstub*' \
        ! -name 'libgcc_s*' \
        ! -name 'libc.*' \
        ! -name 'libc-*' \
        ! -name 'libtinfo*' \
        ! -name 'libcrypto*' \
        ! -name 'libssl*' \
        ! -name 'libdl*' \
        ! -name 'libdl-*' \
        ! -name 'libpthread*' \
        ! -name 'libpthread-*' \
        ! -name 'libncurses*' \
        ! -name 'libncursesw*' \
        ! -name 'libpanel*' \
        ! -name 'libform*' \
        ! -name 'libmenu*' \
        ! -name 'libhistory*' \
        ! -name 'yosys-abc' \
        -delete && \
    # Keep only tcl8.6 directory, remove other subdirs
    find . -mindepth 1 -maxdepth 1 -type d ! -name 'tcl8.6' -exec rm -rf {} + 2>/dev/null || true && \
    # Keep only yosys share data
    cd /opt/oss-cad-suite/share && \
    find . -mindepth 1 -maxdepth 1 ! -name 'yosys' -exec rm -rf {} + 2>/dev/null || true

# ============================================================
# Stage 2: iEDA (source compile)
# ============================================================
FROM common-runtime AS stage-ieda
ARG TARGETARCH

RUN mkdir -p /opt/ieda/bin

# Copy iEDA source
COPY iEDA/ /tmp/iEDA-src/

# Install build dependencies
RUN echo "[iEDA] Installing build dependencies..." && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        g++-10 cmake ninja-build tcl-dev libgflags-dev \
        libgoogle-glog-dev libboost-all-dev libgtest-dev flex libeigen3-dev \
        libmetis-dev libgmp-dev bison libhwloc-dev libcairo2-dev \
        libcurl4-openssl-dev libtbb-dev cargo rustc && \
    update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-10 100 && \
    update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-10 100 && \
    echo "[iEDA] Build dependencies installed."

# cargo build + cmake build + install + cleanup (with persistent caches)
RUN --mount=type=cache,target=/tmp/iEDA-src/src/operation/iIR/source/iir-rust/iir/target,id=cargo-iir \
    --mount=type=cache,target=/root/.cargo,id=cargo-registry \
    --mount=type=cache,target=/tmp/ieda-build,id=ieda-build \
    echo "[iEDA] Building iir-rust (Rust)..." && \
    cd /tmp/iEDA-src/src/operation/iIR/source/iir-rust/iir && \
    cargo build --release && \
    echo "[iEDA] Building for ${TARGETARCH}..." && \
    cd /tmp/iEDA-src && \
    cmake -S . -B /tmp/ieda-build \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMD_BUILD=ON \
        -DCOMPATIBILITY_MODE=ON && \
    cmake --build /tmp/ieda-build -j $(nproc) --target iEDA && \
    find /tmp/ieda-build /tmp/iEDA-src/bin -name iEDA -type f 2>/dev/null | head -1 | xargs -I{} cp {} /opt/ieda/bin/ && \
    if [ -f /opt/ieda/bin/iEDA ]; then \
        echo "[iEDA] Binary copied to /opt/ieda/bin/"; \
    else \
        echo "[iEDA] WARNING: binary not found!" && \
        echo "[iEDA] Searching in /tmp/ieda-build:" && \
        find /tmp/ieda-build -name iEDA -type f 2>/dev/null || true && \
        echo "[iEDA] Searching in /tmp/iEDA-src/bin:" && \
        ls -la /tmp/iEDA-src/bin/ 2>/dev/null || true; \
    fi && \
    mkdir -p /opt/ieda/lib && \
    find /tmp/ieda-build /tmp/iEDA-src/bin -name '*.so*' -type f -exec cp {} /opt/ieda/lib/ \; 2>/dev/null || true && \
    echo "[iEDA] Bundling runtime dependencies..." && \
    if [ -f /opt/ieda/bin/iEDA ]; then \
        ldd /opt/ieda/bin/iEDA 2>/dev/null | grep '=> /' | awk '{print $$3}' | xargs -I{} cp -n {} /opt/ieda/lib/ 2>/dev/null || true; \
    fi && \
    rm -rf /tmp/iEDA-src 2>/dev/null || true && \
    apt-get remove -y --no-autoremove \
        g++-10 cmake ninja-build cargo rustc bison flex \
        tcl-dev libgflags-dev libgoogle-glog-dev libboost-all-dev \
        libgtest-dev libeigen3-dev libmetis-dev libgmp-dev \
        libhwloc-dev libcairo2-dev libcurl4-openssl-dev libtbb-dev && \
    rm -rf /var/lib/apt/lists/* && \
    echo "[iEDA] Build complete (${TARGETARCH})."

# ============================================================
# Stage 3: PDK files
# ============================================================
FROM common-runtime AS stage-pdk

# nangate45 is included in the repo
COPY pdk/nangate45 /opt/pdk/nangate45

# icsprout55 cloned from GitHub (HTTPS for Docker compatibility)
RUN git clone --depth 1 --branch ysyx \
    https://github.com/openecos-projects/icsprout55-pdk.git /opt/pdk/icsprout55

# ============================================================
# Stage 4: Final runtime image
# ============================================================
FROM common-runtime

# Copy yosys standalone
COPY --from=stage-yosys /opt/oss-cad-suite /opt/oss-cad-suite

# Copy iEDA
COPY --from=stage-ieda /opt/ieda /opt/ieda

# Copy PDK
COPY --from=stage-pdk /opt/pdk /opt/pdk

# Copy project scripts and Makefile
COPY scripts/ /opt/scripts/
COPY Makefile /opt/
COPY example/ /opt/example/

# Symlink iEDA to where Makefile expects it (./bin/iEDA relative to /opt)
RUN mkdir -p /opt/bin && ln -s /opt/ieda/bin/iEDA /opt/bin/iEDA && \
    ln -s libtcl8.6.so /opt/oss-cad-suite/lib/libtcl.so

# Set up environment
ENV PATH=/opt/oss-cad-suite/bin:/opt/ieda/bin:${PATH}
ENV LD_LIBRARY_PATH=/opt/ieda/lib:/opt/oss-cad-suite/lib

WORKDIR /workspace
ENTRYPOINT ["make", "-C", "/opt"]
CMD ["sta"]
