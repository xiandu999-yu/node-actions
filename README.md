# node-actions

自动检测 Node.js 最新 GitHub Release（可能是 alpha）和 fnm 最新 Release，修补后交叉编译，并发布给
`luci-app-node-manager` 使用的 GitHub Release 资产。

## 触发

- 每天 UTC 03:00 自动检测一次。
- 也可以在 Actions 页面手动 `workflow_dispatch`。
- 工作流从 GitHub 选择 nodejs/node 的最新 Release（可能是 alpha，例如当前 27.0.0-alpha.0.3.0）和 Schniz/fnm 的最新 Release。
- 只有 Node.js 或 fnm 版本变化时才重新编译；已存在同版本 Release 时跳过。
- `detect` 不在 git checkout 中运行，因此检查已有 Release 时显式使用 `--repo`/`GH_REPO`；存在时还会核对
  `manifest.json`、Node.js 资产、fnm 资产，以及 manifest 中记录的 Node.js/fnm 版本，只有完整且版本匹配
  才跳过。`publish` 阶段也会再次检查同 tag Release，避免并发或异常情况下出现 duplicate release。
- 仓库是 GitHub 的 SHA-256 对象格式；工作流使用手动 `git init --object-format=sha256` + `fetch` 检出，不使用 `actions/checkout`（后者目前仍按 SHA-1 初始化）。

## 产物

- `node-v<version>-linux-arm64-musl.tar.xz`：由 nodejs/node 最新 Release 源码交叉编译，
  目标为 OpenWrt arm64 musl。Node.js 官方不提供 linux-arm64-musl 二进制。
- `fnm-arm64`、`fnm-x64`：由 Schniz/fnm 最新版源码编译的静态 musl 二进制；
 应用 `patches/fnm-openwrt-musl.patch`，使 fnm 识别 arm64-musl。
- `manifest.json`：管理器从 `/releases/latest/download/manifest.json` 读取。

Node.js 构建使用 OpenWrt 24.10.0 的 rockchip/armv8 SDK 交叉工具链（GCC 13.3.0，
musl）。构建选项为 `small-icu`、`--without-lief`、`--v8-disable-temporal-support`。
每个 Release 同时保存这些版本和 SHA256 清单。

Node.js 的 `LINK` 必须指向 `aarch64-openwrt-linux-musl-g++`；使用 `-gcc` 会漏掉
libstdc++，导致最终链接出现大量 `std::` undefined reference。`make` 时通过
`NO_LOAD` 跳过 cctest/embedtest/overlapped-checker，只构建运行所需的 node。
构建目录按 Node.js 版本缓存，`build-node.sh` 不删除已有的 `out/`，所以后续仅 fnm
变化或失败重跑时会从已有编译结果继续。
Node.js 源码包本身已带顶层 `Makefile`，所以是否已配置用生成的 `config.gypi`
和 `out/Makefile` 判断，不能用顶层 `Makefile` 是否存在。
Node.js 构建缓存使用 `actions/cache/restore` + `actions/cache/save`，失败时也能
保留编译结果；`publish` job 在发布前做 SHA-256 感知检出，`gh release create`
使用 `--repo`，否则没有 `.git` 会导致发布阶段报 `not a git repository`。

`scripts/*.sh` 会把相对的 `artifacts` 参数先解析成绝对路径再 `cd` 到构建目录；
否则编译完成后 `cp`/`tar` 会写到一个不存在的相对路径。

fnm 源码的 `rust-toolchain.toml` 固定 Rust 1.88；工作流安装的是 stable 的 musl
targets，因此构建脚本显式设置 `RUSTUP_TOOLCHAIN=stable`。

## manifest.json

```json
{
  "schema": 1,
  "node": {
    "version": "26.15.0",
    "channel": "latest",
    "assets": {
      "arm64": { "file": "node-v26.15.0-linux-arm64-musl.tar.xz", "sha256": "..." }
    }
  },
  "fnm": {
    "version": "1.39.0",
    "assets": {
      "arm64": { "file": "fnm-arm64", "sha256": "..." },
      "x64": { "file": "fnm-x64", "sha256": "..." }
    }
  }
}
```

`luci-app-node-manager` 默认使用本仓库作为 GitHub 构建仓库，并支持在界面中修改。
