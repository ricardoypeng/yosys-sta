# Docker Build System

`make docker` 一键构建包含 **Yosys + iEDA + PDK** 的 Docker 镜像，支持 `linux/amd64` 和 `linux/arm64`。

## 文件结构

```
docker/
├── Dockerfile            # 多阶段构建
├── docker-build.sh       # 构建编排（预处理 → docker build → 清理）
├── docker-compose.yml    # 可选的 Compose 启动方式
├── Makefile              # Docker 相关 make targets
├── .env.example          # 代理/镜像源配置模板
├── .env                  # 实际配置（不提交）
└── oss-cad-suite-linux-{arch}-YYYYMMDD.tgz  # Yosys tarball
```

## 镜像内容

| 组件 | 内容 |
|------|------|
| Yosys | OSS-CAD-Suite 裁剪版 (yosys + abc + 依赖库) |
| iEDA | 时序/功耗分析工具 (源码编译) |
| PDK | nangate45 + icsprout55 工艺库 |
| scripts + Makefile | yosys.tcl / sta.tcl / common.tcl / default.sdc |
| 时区 | Asia/Shanghai (UTC+8) |

## 构建流程

```
make docker  →  bash docker/docker-build.sh
                  │
                  ├─ 1. 检查/创建 docker/.env（首次交互配置代理/镜像源）
                  ├─ 2. uname -m 检测架构 → x86_64=amd64 / aarch64=arm64
                  ├─ 3. [x86_64] 提示建议使用原生 make sta，按 Enter 继续
                  ├─ 4. 查找/下载 OSS-CAD-Suite tarball
                  ├─ 5. Docker build (多阶段):
                  │     Stage common-runtime: ubuntu:22.04 + tzdata + 运行时依赖 (TZ=Asia/Shanghai)
                  │     Stage stage-yosys:    解压 tarball → 裁剪 OSS-CAD-Suite
                  │     Stage stage-ieda:    COPY iEDA/ → cargo + cmake 编译
                  │     Stage stage-pdk:      nangate45 + git clone icsprout55
                  │     Stage final:          组装 + ENV + ENTRYPOINT
                  ├─ 6. 清理 tarball 硬链接
                  └─ 7. docker builder prune --force 释放 BuildKit 缓存
```

### 源码编译缓存

利用 BuildKit cache mount 跨 build 保留编译产物：

| Cache ID | 路径 | 内容 |
|----------|------|------|
| `cargo-registry` | `/root/.cargo` | Rust crate 索引和依赖 |
| `cargo-iir` | `iir-rust/iir/target` | Rust 编译产物 (libiir.a) |
| `ieda-build` | `/tmp/ieda-build` | cmake 构建目录 (.o 文件) |

查看/清理：`docker buildx du` / `docker buildx prune`

## 配置

### docker/.env

```bash
DOCKER_MIRROR=              # Docker Hub 镜像（替换 FROM registry）
APT_MIRROR=mirrors.tuna.tsinghua.edu.cn  # APT 源镜像
HTTP_PROXY=http://proxy:port   # 代理（daemon 拉取镜像 + 容器内 git + host 下载 tarball；apt 不走代理）
HTTPS_PROXY=http://proxy:port
```

## 命令参考

```bash
make docker        # 一键构建（自动检测架构，构建后自动释放 BuildKit 缓存）
make docker-sta    # 在容器中运行综合 + STA
make docker-clean  # 清除所有 Docker 产物（镜像/缓存/tarball/.env/submodule）
make docker-prune  # 手动释放 BuildKit 缓存
```

## 使用

```bash
# 默认 GCD 示例
docker run --rm yosys-sta:arm64

# 自定义设计
docker run --rm \
  -v /path/to/rtl:/data -v /path/to/out:/opt/result \
  -e RTL_FILES="/data/*.v" -e DESIGN=mydesign -e SDC_FILE="/data/my.sdc" \
  yosys-sta:arm64

# 通过 make target
make docker-sta DESIGN=mydesign RTL_FILES="/data/*.v" SDC_FILE="/data/my.sdc"
```

## 验证

Host 与 Docker 输出应一致（网表、面积、时序、功耗），仅时间戳时区不同：

```bash
make docker
docker run --rm -v /tmp/out:/opt/result yosys-sta:arm64
```

## 多架构

| 架构 | iEDA 来源 | 首次耗时 | 适用场景 |
|------|----------|---------|---------|
| amd64 | 源码编译（cargo + cmake） | ~11min | Linux 服务器、CI |
| arm64 | 源码编译（cargo + cmake） | ~11min | Apple Silicon Mac |

> ARM64 必须在原生 ARM64 机器上构建（如 Apple Silicon Mac）。x86 QEMU 模拟编译 iEDA 需 2h+。
> x86_64 推荐直接使用原生 `make sta`，更快且无需 Docker 开销。
