# GPT Usage

[![GPT Usage CI](https://github.com/anyran/GPTUsage/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/anyran/GPTUsage/actions/workflows/ci.yml)

GPT Usage 是一个常驻 macOS 状态栏的 ChatGPT 用量指示器。

从 [GitHub Releases 下载最新版](https://github.com/anyran/GPTUsage/releases/latest)。适用于 Apple 芯片 Mac 和 macOS 14 或更高版本。打开 DMG，将 **GPT Usage** 拖入 **Applications**。当前版本使用 ad-hoc 签名，尚未通过 Apple 公证。

## 当前功能

以下说明对应当前开发分支。GitHub Releases 上的安装包仍按各自的版本说明提供功能。

- 状态栏图标显示当前账号实际返回窗口的用量百分比
- 弹出面板按订阅类型显示可用窗口、剩余额度、重置倒计时和配速
- 配速使用正负百分数表达
  - 正数表示低于按时间计算的预期用量
  - 负数表示高于按时间计算的预期用量
- 只读同步本机 Codex 登录状态，支持登录文件创建、替换、切换账号和退出登录
- 通过浏览器 OAuth 添加或重新授权 ChatGPT 账号，提供倒计时、取消、重新打开浏览器和重试
- 每 60 秒自动刷新，也可以手动刷新。各账号分别显示凭据来源和同步状态
- 在「全部账号」对比五小时与每周剩余额度、重置时间和同步结果
- 可在剩余额度降至 20%、10%、5% 时接收 macOS 通知，确认额度恢复后也可提醒
- 在「用量日历」按本机日期查看 Codex Token 用量、模型分布和 API 等效费用估算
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

### 通过浏览器登录

在菜单栏点击 **登录 ChatGPT**，或打开 **设置 → 账号 → 添加账号**。登录窗口会显示授权进度。GPT Usage 在本机回环接口等待浏览器回到 `http://localhost:1455/auth/callback`，校验本次授权的 `state`，再通过 PKCE 用授权码换取令牌。即使没有安装 Codex 或没有 `auth.json`，也可以登录。

- 授权等待时间为 5 分钟。关闭浏览器后，可以在倒计时结束前点击 **重新打开浏览器**。取消登录或关闭登录窗口会结束等待。
- 端口 1455 被占用时，请先结束其他 Codex 登录流程再重试。不要把回调地址、授权码或凭据发给别人。
- 浏览器收到授权后请返回应用查看结果。凭据保存在 GPT Usage 的 macOS 钥匙串项目中。若显示 **已登录，用量尚未同步**，可直接 **重试同步**，也可在账号设置移除已保存的凭据。
- 在 **设置 → 账号** 展开某一行，查看来源、同步结果和上次更新时间。**重新授权** 需要选择原账号，添加其他账号请使用 **添加账号**。

### 读取本机 Codex

应用只读访问 `~/.codex/auth.json`。开启 **设置 → 自动化 → 自动刷新用量** 后，应用约每 5 秒检查一次文件信息，变化稳定后重新同步。关闭自动刷新后，可在 **设置 → 账号 → 本机 Codex** 点击 **重新读取**。切换或退出 Codex 时，旧账号保留历史记录，失去登录来源的账号会标记为需要登录。

同一个账号同时来自钥匙串和 Codex 时，应用优先使用自己的 OAuth 凭据，只为自己的凭据刷新令牌。**移除账号** 会要求确认，随后删除对应的 GPT Usage 钥匙串凭据及本地额度历史，并停止自动导入对应的本机 Codex 账号。可在该账号登录 Codex 后点击 **恢复导入**。这些操作不会修改 Codex 登录文件、退出 ChatGPT 网页或删除 Codex 会话。

用量请求使用 ChatGPT 的内部 `wham/usage` 接口。各账号按实际返回的五小时和每周窗口显示。只有每周窗口的账号不会显示虚构的五小时额度。没有重置时间时，应用保留实测百分比并暂停该窗口的倒计时和预测。

### 比较账号和接收额度通知

打开 **用量概览 → 全部账号**，可按剩余额度、最早重置时间或邮箱排序。若有多个窗口，按剩余额度排序会取该账号所有已知窗口的最低剩余百分比。点击一行可以切换当前账号并查看走势。同步失败时请留意上次更新时间。

**设置 → 通知** 中的额度通知默认关闭。主动开启时，应用才会请求 macOS 通知权限。可单独选择 20%、10%、5% 三档阈值、恢复提醒，以及是否显示账号名称。账号名称默认隐藏。若系统拒绝通知，可在 **系统设置 → 通知 → GPT Usage** 调整。

每个账号的五小时和每周窗口独立记录。首次有效同步建立基线。之后每个阈值每周期最多提醒一次，单次跨过多档时只发最紧急的一条。只有在旧窗口结束且新数据确认剩余额度增加时才发恢复通知。应用退出、未刷新、没有可用的重置时间或同步失败时无法判断新提醒。关闭自动刷新后，提醒随手动同步检查。

### 查看本机用量日历

在 **用量概览 → 用量日历** 切换月份或选择日期，查看当日 Token、输入输出、事件数、模型分布和较前一日的变化。无需先添加 ChatGPT 账号。日历按本机时区汇总 `~/.codex/sessions` 和 `~/.codex/archived_sessions` 的 JSONL 根会话，只统计 `thread_source=user` 的记录。缺少有效时间戳的事件仍可计入总数，不分配给任何日期。

日历覆盖本机所有账号。切换 ChatGPT 账号不会改变日历。应用仅在内存中缓存逐文件和逐日汇总，文件变化或删除后在下一次扫描更新。关闭 **设置 → 通用 → 显示 API 等效费用估算** 可以隐藏费用。缺少部分模型价格时，显示的下限仅包含已知模型。订阅账单以官方记录为准。

应用不会拦截或改写 Codex 的请求，也不模拟 Codex 的 User-Agent。可选的额度预热会发送真实请求，默认关闭。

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

只运行离线单元测试时执行以下命令。测试宿主不加载本机账号、不启动预热或自动刷新。OAuth 测试使用模拟响应和系统分配的本机回环端口，不打开真实浏览器或联系 ChatGPT。脚本会核对 Xcode 的测试结果，未执行测试、失败或跳过测试都会使检查失败。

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
