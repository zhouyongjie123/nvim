# Java 开发环境（Neovim）

jdtls + nvim-java 的完整配置。核心目标：在 Neovim 里做 Java 开发要达到 IDEA 的日常体验。

## 一、先修的一个底层问题（重要）

之前你机器上 `java` / `gradle` / `mvn` 在**非交互 shell 里全部失效**（exit 126）。

原因：asdf 的 shim 内容是 `exec asdf exec java`，依赖两个环境变量：

- `ASDF_DATA_DIR` —— 只写在 `~/.zshrc`（`.zshrc` 仅对交互式 shell 生效）
- `asdf` 本体 —— 在 `~/.asdf/asdf`，不在 `PATH` 里

所以 nvim 的终端运行面板、mason、jdtls 拉起的子进程都找不到 java。修复方式：把这两个变量提到 `~/.zshenv`（对所有 shell 生效）：

```sh
export ASDF_DATA_DIR="$HOME/.asdf/data"
export PATH="$ASDF_DATA_DIR/shims:$PATH:$HOME/.asdf"
```

验证（纯净环境也应该能跑）：

```sh
env -i HOME=$HOME PATH=/usr/bin:/bin /usr/bin/zsh -c 'java -version; gradle --version; mvn -v'
```

## 二、JDK 版本策略（不用担心「JDK21 不兼容 JDK17 项目」）

两个 JDK 是**完全独立**的两件事：

| 用途 | 谁在用 | 你的配置 |
| --- | --- | --- |
| 运行 jdtls 本身 | jdtls 这个 JVM 进程 | **JDK 21**（jdtls 1.54 硬性要求 21~25，给 17 直接起不来） |
| 编译你的代码 | `javac`，目标版本由项目决定 | **JDK 17**（Redan 的 `sourceCompatibility`），clients 模块是 11 |

这和 VS Code 的 Java 插件、IDEA 的机制一样：IDE 用一个较高的 JDK 跑自己，按项目配置编译你的代码。

`after/lsp/jdtls.lua` 里两个 JDK 都登记在 `java.configuration.runtimes`，JDK17 标了 `default = true`，所以不认识的项目按 17 处理。

## 三、文件结构与职责

```
init.lua                                    # 加了 { import = "plugins.lang.java" }
after/lsp/jdtls.lua                         # LSP settings + 启动环境（JAVA_HOME/PATH/堆上限）
java-format.xml                             # Eclipse formatter profile（空格缩进，不是 Tab）
lua/plugins/lang/java/nvim-java.lua         # 启动 jdtls、挂 Java 键位
lua/plugins/lang/java/conform.lua           # java 的保存时格式化走 LSP
lua/config/keymaps/java-code-keymaps.lua    # Java buffer 专属键位（<leader>J*）
lua/config/keymaps/java-build-keymaps.lua   # Gradle/Maven 构建键位（<leader>rj*）
```

四个容易踩的坑，都已经在配置里处理：

1. **`init_options.bundles` 绝对不能写成空表**。nvim-java 把 java-debug/java-test/lombok 的 jar 塞在这里；
   `vim.lsp.config` 的合并是 `tbl_deep_extend("force")`，空表会把那串 jar 全部覆盖，调试和测试静默失效。

2. **`cmd_env` 必须写在 `after/lsp/jdtls.lua`，不能写在插件 `init` 里**。nvim-java 是被 `FileType java`
   触发的，插件 init 执行时机晚于配置解析，实测拿到的 `cmd_env` 是 nil，jdtls 会用系统 java（17）起不来。

3. **Gradle wrapper 必须关掉（这是「打开就卡死」的元凶）**。
   Redan 没有 `gradlew` / `gradle-wrapper.properties`（项目约定直接用 asdf 的 gradle）。
   而 jdtls 用的 buildship 默认 `wrapper.enabled = true`，找不到 wrapper 就无限重试同步：
   ```
   No previous Gradle project at /home/zyj/project/redan, it must be synchronized   ← 刷屏
   ```
   后果：项目永远导入不进去 + 一个不停重试的任务把编辑器拖住。
   修法：`java.import.gradle.wrapper.enabled = false` + `java.import.gradle.home` 指向 gradle 安装目录。

4. **`vim.lsp.config['*'].capabilities` 被 blink 覆盖（这是「按键没反应」的元凶）**。
   blink.cmp 的 `plugin/blink-cmp.lua` 执行：
   ```lua
   local user_caps = vim.lsp.config['*'] and vim.lsp.config['*'].capabilities
   vim.lsp.config('*', { capabilities = require('blink.cmp').get_lsp_capabilities(user_caps) })
   ```
   `user_caps` 为 nil 时，结果只剩 `textDocument.completion` **一项**（nvim 默认有 27 项）。
   按 LSP 协议，client 不声明支持的能力 server 不会注册，于是：
   格式化 / codeAction（整理 import）/ hover / rename / 跳转定义 **全部缺失，且不报任何错**。
   修法：在 `init.lua` 里 `lazy.setup()` 之前预先把 `make_client_capabilities()` 种到 `'*'` 上。

### 自查：能力是否完整

```vim
:lua =vim.tbl_keys(vim.lsp.config['*'].capabilities.textDocument)
```
应该是 28 项（含 formatting / codeAction / hover / rename / definition）。
如果只剩 `completion`，就是坑 4 复发了。

⚠️ **不要用 `server_capabilities.documentFormattingProvider` 判断 jdtls 是否正常。**
jdtls 的这些能力是通过 **动态注册**（`client/registerCapability`）在 initialize 之后推送的，
不写进静态的 `server_capabilities` 表，所以那个字段永远是 `nil`。实测（`/tmp/jsimple/App.java`）：

```
format     → 返回 3 处 edit
hover      → "void App.main(String[] args)"
definition → 1 个位置
codeAction → 10 个可用操作
```

想看动态注册了什么：

```vim
:lua =vim.lsp.get_clients()[1].dynamic_capabilities  -- nvim 0.12
" 或看日志：grep registerCapability ~/.local/state/nvim/lsp.log
```

## 四、键位

### Java 专属（`<leader>J`，只在 jdtls 连接的 Java buffer 生效）

| 键 | 作用 |
| --- | --- |
| `<leader>Jo` | 整理 import（等价 IDEA `Ctrl+Alt+O`，顺带删无用 import） |
| `<leader>Jf` | 格式化（保存时也会自动跑） |
| `<leader>Jv` / `Jc` / `Jm` / `JF` | 提取变量 / 常量 / 方法 / 字段（支持 visual 选区） |
| `<leader>Jr` / `Js` / `Jl` | 运行 main / 停止 / 切换运行日志 |
| `<leader>Jt` / `JT` | 跑当前测试方法 / 当前测试类 |
| `<leader>Jd` / `JD` | 调试当前测试方法 / 测试类 |
| `<leader>Jx` | 调试 main（弹出配置选择） |
| `<leader>Jb` | 编译整个工作区（等价 IDEA Build Project） |

断点、步进、变量窗口沿用你已有的通用键位：`<leader>dp`（断点）、`F6`~`F10`（步进/暂停/终止）、
`<leader>Ds`（变量）、`<leader>Du`（开关调试面板）、`<leader>ru`（继续）。

### Gradle / Maven 构建（`<leader>rj`，复用你的底部运行面板）

| 键 | 作用 |
| --- | --- |
| `<leader>rjc` | 编译（`gradle compileJava` / `mvn compile`） |
| `<leader>rjt` | 测试（`gradle test` / `mvn test`） |
| `<leader>rjb` | 打包，跳过测试 |
| `<leader>rjd` | 依赖树（import 报红时先看这个） |
| `<leader>rjr` | 运行 Spring Boot（`bootRun` / `spring-boot:run`） |
| `<leader>rjh` | 列出所有 task / 生命周期 |

工作目录会自动定位到 `settings.gradle.kts`（或顶层 `pom.xml`）所在层，
所以在你 `bizs/svc/insight/` 子模块里按快捷键，跑的还是整个工程。

## 五、格式化

- `java-format.xml` 显式指定**空格缩进 4、行宽 120、花括号不换行**。
  JDT LS 出厂默认是 Tab，不指定的话第一次保存会把整份文件改成 Tab，一次几百行 diff。
- import 排序按项目现状（`cn/com/org` 在前，`java/javax` 在后）。
  注意 jdtls **不支持组间插空行**（那是 IDEA 独有的），所以整理 import 后 `java.*` 前的空行会消失。
- 保存格式化由 conform 统一调度；`formatters_by_ft.java = { lsp_format = "prefer" }`
  确保 java 只走 LSP，不会被全局的 `"*" = trim_whitespace` 抢走。

## 六、内存

你的机器 15G 内存，可用只剩 ~1.5G，swap 已满。`after/lsp/jdtls.lua` 里给 jdtls 加了
`-Xmx2g -XX:MaxMetaspaceSize=512m`。nvim-java 原本只给 `-Xms1G` 不给上限，
JVM 会按物理内存 1/4 取到 3.7G，开 Redan 这种工程会直接把机器压进 swap。

如果还是卡，可以再降到 `-Xmx1536m`。

## 七、首次打开大项目的注意事项

Redan 是 47 个模块的 Gradle 工程（Kotlin DSL）。首次导入要跑一次 Gradle 配置阶段，
**冷缓存下要几分钟，预热后 18 秒**。

配置里做了**缓存预热**（`nvim-java.lua` 的 `prewarm_gradle`）：打开 Java 文件时在后台静默跑一次
`gradle projects`，跑完写 marker 到 `~/.cache/nvim/jdtls-prewarm-<项目名>`。
之后 jdtls 的 tooling API 同步直接命中缓存。`settings.gradle.kts` 改动时间晚于 marker 时会重新预热。

实测数据（Redan，`ExtSelfSerService.java`）：

```
命令行 gradle projects        →  12 秒，解析 47 个模块
jdtls 索引完成                →  18 秒（缓存预热后）
诊断                          →  0 错误 0 警告
补全                          →  14 个候选项
引用搜索                      →  21 处（跨文件）
```

导入进度会有提示：`jdtls 正在导入项目…` → `jdtls 索引完成`。

- 改了 `build.gradle.kts` 之后：`:JavaBuildBuildWorkspace` 强制重建，比重启 LSP 快
- 想手动重跑导入：`:LspRestart jdtls`
- 看 jdtls 在干什么：`:LspLog`（日志在 `~/.local/state/nvim/lsp.log`）
- 看导入是否失败：`grep "Synchronize project" ~/.cache/nvim/jdtls/workspace/*/.metadata/.log`

**如果导入失败**，日志里会是 `Synchronize project xxx failed due to an error connecting to the Gradle build`。
先单独确认 gradle 本身能跑通：

```bash
cd ~/project/redan
JAVA_HOME=~/.asdf/data/installs/java/temurin-17.0.21.1+2 \
  ~/.asdf/data/installs/gradle/8.14/bin/gradle projects
```

能看到 `+--- Project ':bizs:svc:insight'` 这样的树（47 个）就说明 gradle 没问题，问题在 jdtls 侧
（多半是 wrapper 又开回来了，见第三节坑 3）。

**诊断时注意两个假象**：

1. `/tmp` 下的项目会因为沙箱限制写不了 `build/`，报
   `FileSystemException: .../build/reports/...: Operation not permitted`。
   这不是配置问题，换到 `~/` 下的真实项目测即可。
2. `server_capabilities.documentFormattingProvider` 永远是 `nil`（jdtls 用动态注册），
   别拿它判断导入是否完成。判据应该用 `workspace/symbol` 能不能查出结果。

## 八、Spring Boot 工具（按需启用）

`spring-boot-tools`（application.yml 补全、`@ConfigurationProperties` 跳转）是 227MB 的包。
当前下载环境太慢，配置里做成「装好就启用」：

```lua
spring_boot_tools = { enable = spring_boot_tools_ready() }
```

想启用，把包解压到 `~/.local/share/nvim/nvim-java/packages/spring-boot-tools/1.55.1/extension/` 即可，
下次打开 Java 文件自动生效。

## 九、验证命令

```bash
# 1. 环境（纯净 shell 也要能跑）
env -i HOME=$HOME PATH=/usr/bin:/bin /usr/bin/zsh -c 'java -version'

# 2. Gradle 能离线编译 Redan（依赖缓存完整的话）
cd ~/project/redan && JAVA_HOME=~/.asdf/data/installs/java/temurin-17.0.21.1+2 \
  ~/.asdf/data/installs/gradle/8.14/bin/gradle :bizs:svc:insight:compileJava --offline

# 3. Neovim 里
nvim ~/project/redan/settings.gradle.kts
#   :checkhealth vim.lsp
#   :LspInfo            -> 应该看到 jdtls attached
#   :lua =vim.lsp.get_clients()[1].config.root_dir
```
