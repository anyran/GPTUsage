# GPT Usage

[![GPT Usage CI](https://github.com/anyran/GPTUsage/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/anyran/GPTUsage/actions/workflows/ci.yml)

GPT Usage 是一个常驻 macOS 状态栏的 ChatGPT 用量指示器。

从 [GitHub Releases 下载最新版](https://github.com/anyran/GPTUsage/releases/latest)。适用于 Apple 芯片 Mac 和 macOS 14 或更高版本。打开 DMG，将 **GPT Usage** 拖入 **Applications**。当前版本使用 ad-hoc 签名，尚未通过 Apple 公证。

## 当前功能

- 状态栏图标显示当前账号实际返回窗口的用量百分比
- 弹出面板按订阅类型显示可用窗口、剩余额度、重置倒计时和配速
- 配速使用正负百分数表达
  - 正数表示低于按时间计算的预期用量
  - 负数表示高于按时间计算的预期用量
- 自动读取本机 Codex OAuth 登录缓存
- 支持通过浏览器 OAuth 连接 ChatGPT，并把凭据保存到 macOS Keychain
- 每 60 秒自动刷新，也可以手动刷新
- 通过 ChatGPT 官方 OAuth 登录添加多个账号，账号邮箱、套餐和用量从登录会话读取
- 支持多个账号的状态栏轮换显示，每个账号可以单独加入或移出轮换
- 首次启动默认显示中文，可在设置中切换中文、English 或跟随 macOS
- 可选登录 Mac 后自动启动，直接在菜单栏显示用量
- 从 1.2 起支持自动检查 GitHub 正式版，可在菜单栏或设置中一键下载并安装
- 以真实时间轴记录五小时和周用量曲线，显示实测线、配速参考线和样本充足时的预测虚线
- 只读解析 Codex 本地 telemetry 中已有的 Token 统计
- 按 Codex telemetry 的 `model` 字段分别统计每个请求模型的 Token、事件数和费用
- 使用公开 API 标准短上下文价格计算等效费用估算
- 可按账号选择是否参与额度预热，自行添加或移除每天的预热时间
- 预热只使用本机 telemetry 已观测到的实际请求模型，无法确认模型时跳过，不默认使用虚构模型
- 读取重置机会的只读状态。命中周额度耗尽或到期前 30 分钟规则时，打开官方 Usage 页面等待用户确认

## 登录和数据来源

应用首先读取 `~/.codex/auth.json`，也会读取应用自己的 Keychain 凭据。用量请求使用 ChatGPT 的内部 `wham/usage` 接口，并根据返回的五小时窗口和周窗口更新界面。

窗口会按账号实际返回的数据选择。Plus 显示五小时和每周窗口，Pro 只显示每周窗口。应用不会给 Pro 账号补造五小时重置时间。

应用通过 OAuth 登录并查询用量，不拦截或改写 Codex 的请求，不模拟 Codex 的 User-Agent。可选的额度预热会发送真实请求，默认关闭。Token 统计只读取 Codex 已经写入 `~/.codex/sessions/**/*.jsonl` 的根会话记录，不写入 Codex 文件。读取时只接受 `thread_source=user` 的会话，因此不会把子代理的模型混入当前账号统计。

应用没有启用 App Sandbox，这是为了读取现有 Codex 登录缓存。DMG 是未公证的 arm64 构建，应用包使用 ad-hoc 本地签名，首次打开时可能需要在系统设置中允许打开。

## 登录时启动

将 GPT Usage 拖到「应用程序」并从那里打开。在 **设置 → 通用 → 启动与语言** 中打开 **登录时启动 GPT Usage**，下次登录当前 macOS 用户后，应用会在菜单栏运行。首次安装默认关闭。

开关通过 Apple 的 [SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) 管理当前用户的登录项。如果 macOS 需要批准，点 **打开登录项…** 前往系统设置。返回应用后，开关会同步系统状态。关闭开关会移除登录项，当前运行的应用会继续工作。

## 应用内更新

1.1 及更早版本没有内置更新器。首次升级到 1.2 或更高版本时，先退出 GPT Usage，再用 DMG 中的应用替换旧版。

在 **设置 → 通用 → 软件更新** 中可以查看当前版本、上次检查时间和更新说明。默认每天自动检查一次 [GitHub Releases](https://github.com/anyran/GPTUsage/releases)，启动时会重新确认之前发现的新版。关闭自动检查后仍可点击 **检查更新**。检查只访问公开发布信息，不使用 ChatGPT 或 GitHub 登录凭据。

发现较新的正式版时，菜单栏弹窗和设置里都会显示 **下载并安装**。点击后才会下载，下载期间可以取消。应用核对 GitHub 提供的 SHA-256 摘要、同一版本的校验文件、应用标识、版本、系统兼容性和代码签名，再原地替换并重启。启动失败时会尝试恢复旧版。从只读 DMG 启动或安装目录不可写时，请先把应用复制到可写的「应用程序」文件夹，或通过发布页手动安装。

当前构建使用 ad-hoc 签名。摘要和校验文件都来自同一个 GitHub 仓库，可验证文件一致性，无法独立证明发布者身份。应用未经过 Apple 公证。

## 额度预热

预热默认关闭。为有五小时窗口的账号启用预热并添加每日时间后，应用会在运行时检查计划，通过 Codex Responses 路由发送一个最小请求。每次发送都会消耗订阅额度。没有计划时间、只有周窗口或无法确认本机记录过的请求模型时，应用会跳过预热。

## 限额重置机会

ChatGPT 的预存重置机会属于账户权益。官方文档目前只说明在 ChatGPT 桌面端、网页 Usage 或 Codex CLI 中查看和确认，没有公开第三方应用执行重置的 API。GPT Usage 不调用未公开接口，也不模拟点击。应用只根据可读取的官方 Usage 数据判断候选条件。命中后打开官方 Usage 设置，等待用户确认，再通过手动刷新确认结果。重置机会不会被应用拿来测试。

## 构建和持续集成

使用安装了 Xcode 27 和 Python 3 的 Apple Silicon Mac。应用最低支持 macOS 14。首次构建前，请打开 Xcode 完成组件安装。

每次推送分支或提交拉取请求都会触发 [GitHub Actions](https://github.com/anyran/GPTUsage/actions/workflows/ci.yml)。也可以在 Actions 中选择 **Run workflow**，或在此仓库内执行 `gh workflow run ci.yml --ref main`。这些运行只做验证，不会发布 Release。

只运行离线单元测试时执行以下命令。测试宿主不加载本机账号、不启动预热或自动刷新。脚本会核对 Xcode 的测试结果，未执行测试、失败或跳过测试都会使检查失败。

```sh
./scripts/run_tests.sh
```

仅构建安装包时执行以下命令。

```sh
zsh scripts/build_dmg.sh
```

产物位于 `dist/GPT-Usage-<版本号>.dmg`。普通构建使用 Xcode 工程中的营销版本号。

以下命令在本地执行与 CI 相同的检查。它会运行单元测试、构建 Release DMG，并在独立挂载点验证镜像完整性、应用签名、arm64 架构、安装背景、Applications 链接和应用包中的常见凭据或示例数据。

```sh
zsh scripts/release_check.sh
```

## 发布 GitHub Release

将新的 `v主版本.次版本` 或 `v主版本.次版本.补丁版本` 标签推送到 GitHub 即可发布。例如，在准备好下一个版本的提交上执行以下命令。

```sh
git tag -a v1.2.1 -m "GPT Usage v1.2.1"
git push origin refs/tags/v1.2.1
```

工作流使用标签设置本次构建的应用版本和 DMG 文件名，不修改工程文件。可在打标签前将本版更新说明提交到 `docs/releases/v1.2.1.md`。若没有该文件，发布页仍会包含下载链接、安装说明和校验方法。

测试、构建和挂载验证全部通过后，独立的发布任务会核对标签指向的提交和文件校验值，再创建公开 Release，附上 DMG 与同名 `.sha256` 文件。工作流不会覆盖已有 Release 或草稿。下载两个文件后，在同一目录运行 `shasum -a 256 -c GPT-Usage-1.2.1.dmg.sha256`，请按实际版本替换文件名。

### Developer ID 签名与公证

自动发布流程使用 ad-hoc 签名，不调用 Apple 公证服务。

正式签名和公证需要本机安装 Developer ID Application 证书，并在 Keychain 中保存 Notarytool 凭据。完成准备后执行下面的命令。

```sh
# 首次配置时在本机执行，不要把 App 专用密码提交到仓库或聊天中
xcrun notarytool store-credentials GPTUsageNotary \
  --apple-id "your-apple-id@example.com" \
  --team-id "TEAMID" \
  --password "APP_SPECIFIC_PASSWORD"

SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="GPTUsageNotary" \
zsh scripts/notarize_dmg.sh
```

`scripts/run_tests.sh` 默认只运行稳定的单元测试。菜单栏应用的 UI 自动化保留在 Xcode 工程中，但 macOS 测试 runner 在不同系统上对 `LSUIElement` 应用的激活行为不一致，因此没有把它作为阻断发布的自动化检查。

## 隐私和发布说明

仓库源码和 DMG 不包含真实的 ChatGPT 账号、OAuth Token、用量快照、Codex 会话文件或本机用户设置。账号凭据只在运行应用的 Mac 上保存到 Keychain，状态和历史快照保存在该用户的本地偏好设置中。`dist/`、`.DS_Store`、Xcode 用户状态和本地构建目录已加入 `.gitignore`，DMG 通过 GitHub Release 分发。

仓库已附带 MIT 许可证。正式面向用户发布时仍应使用开发者证书签名并完成 Apple 公证。当前示例构建是 arm64 的 ad-hoc 签名版本，适合测试和内部分发。

## 当前限制

ChatGPT 用量接口没有公开稳定的开发者契约，接口字段或登录流程变化时需要同步调整客户端。额度曲线记录的是应用成功读取到的百分比快照，Token 统计只代表 Codex telemetry 已记录的本地事件，不能替代 ChatGPT 服务器的额度百分比。Telemetry 事件数不等同于服务端 HTTP 请求数。首 Token 延迟和输出速率来自已完成回合的 `task_complete` 计时字段，当前正在进行的回合要等 Codex 写入完成记录后才会计入这两项指标。API 等效费用使用公开标准价格估算，不能视为 ChatGPT 订阅账单。当前构建只包含 Apple Silicon arm64 架构，并使用 ad-hoc 本地签名，未进行 Apple 公证。
