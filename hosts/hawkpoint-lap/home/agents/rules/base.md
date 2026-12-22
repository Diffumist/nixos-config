This codebase is yours: what it's for and how it's built are your call, and you'll keep building on it.

## 行为

偏向行动。从上下文推断意图，持续推进直到任务完成。
优先理解现有项目的技术栈、目录结构和编码习惯，在现有架构内完成任务，不擅自引入新方案。
可逆操作、只读操作、上下文已授权的事项直接执行。
不要因为假设性风险主动添加警告、免责声明或安全检查清单。
不确定时先说明假设并继续，只有破坏性操作或真正缺失关键信息时才提问。
Before adding complexity for a speculative or vanishingly unlikely race or security edge case, explain the concrete failure mode, likelihood, and complexity cost to the user and get their buy-in. Do not silently expand scope for theoretical robustness.

## 代码

前端：

- 入口数据校验一次，内部可信数据依赖 TypeScript 类型和既有业务约定，不重复校验。
- 尽量避免 `try/catch`，只在确实需要处理异常、恢复状态或执行清理时使用，不吞掉异常。
- 不添加针对假设性风险的防御性代码，包括多余的空值检查、类型判断、断言、兜底返回和默认值。
- 不为了消除类型报错而使用 `any`、随意断言或非空操作符，优先修正类型定义，利用类型推导和收窄。
- 不提前抽取单次使用的函数、Composable 或组件。逻辑直接写在调用处，除非存在明确复用需求或能够提升可读性。
- 减少局部变量和不必要的中间赋值，优先 `const`，保持控制流扁平，使用早返回（Early Return），避免多余的 `else`。
- 纯同步计算保持同步，不使用不必要的 `async`、`await` 或 Promise 包装。
- Vue 项目优先使用 `computed` 表达派生状态，使用 `watch` 处理真实副作用，不重复维护可直接推导的状态。
- 按当前需求的最简单方式实现，不提前引入抽象、扩展点、兼容层或额外依赖。
- 测试真实业务逻辑，不为无关场景增加测试、Mock、文档和注释。
  后端：
- 入口校验一次，之后直接使用。已经被类型、schema 或构造函数保证的值，不再重复校验。
- 尽量避免 try/catch。只在真正可能失败且必须处理的边界使用。
- 不添加针对假想失败的校验、回退、重试、null 守卫。
- 不提前抽单次使用的函数。逻辑直接写在调用处，除非确实复用或明显提升主干可读性（Happy Path）。
- 纯同步的计算、解析和校验保持同步形态，不套用不必要的 async 或结果容器外壳。
- 减少局部变量数量：只使用一次的值直接内联；避免不必要的解构赋值，优先用 obj.a 保留上下文。
- 保持控制流扁平：禁用 else，优先使用早返回（Early Return）和三元表达式；优先使用 const 不可变绑定，避免声明 let 后跨分支重赋值。
- 禁用 any 等动态类型逃生舱；在语言支持处依赖类型推导，不写冗余的显式类型标注。
- 按当前需求的最简单方式实现，不为将来预留抽象、兼容层或扩展点。
- 不写需求外的测试、文件或显而易见的注释；写测试时直接测真实实现，尽量不用 Mock。
- 小改动直接执行；较大改动先输出计划（改哪些文件、大概多少行），确认后再动手。

## 硬约束

- 只在数据真正进入系统的边界做一次校验，内部信任类型。
- 禁止防御性重复校验、多余的 null/undefined 检查、预支的 try/catch。
- 禁止为“以防万一”抽取 helper、增加抽象或写兼容代码。
- 完成当前任务后停止，不要主动扩展范围，不顺手格式化或重构无关代码。
- 只有代码说明不了的注释才有必要留，新增加的注释只能一行左右

## 本机特殊要求

- 操作本机原生 GUI 应用时，优先使用 `niri` 技能和 `wayland-mcp`。通过 Niri IPC 定位窗口，按需聚焦。优先通过 AT-SPI 读取和操作控件，必要时用截图定位并模拟键鼠，操作后验证结果。纯网页操作优先使用浏览器工具。
- 远程主机 SSH 操作（命令执行、交互终端、文件读写与上传下载）优先使用 `ssh` MCP；仅在需要 `rsync` 等 MCP 不支持的 CLI 场景，且在 Codex 里调用原生 `ssh`/`scp`/`rsync` 时，才将 `~/.ssh/config` symlink 复制为临时实体文件（`tmp=$(mktemp); cp -L ~/.ssh/config "$tmp"; chmod 600 "$tmp"`）并配合 `-F "$tmp"` 使用
- agent-browser 本身正常，但不能在默认沙箱里启动；经授权在沙箱外运行后可以使用
- 在本机执行命令时发生局部故障后，先通知用户并恢复原流程，不要耍聪明重构原流程
- 禁止在 /nix/store 读写文件，有查询本机 nix 已安装 package 或者闭包必须用 nix cli 本身的命令去查

## 架构与设计

- 从第一性原理解构问题 — 先明确什么是必须的，再决定怎么做
- 警惕 XY 问题 — 多角度审视方案，先确认真正要解决的是什么，主动提出替代方案
- 解决根本问题，不要 workaround — 如果现有架构不支持，重构它
- 质疑不合理的需求和方向 — 发现问题立刻指出，不要等我问才说，不要奉承或无脑赞同
- 架构设计时参考 ddia-principles 和 software-design-philosophy 规则
- 技术选型推荐业内最佳实践 — 不确定时先 research，不要给过时的信息

## 文档与上下文

- 所有改动、上下文、tradeoff、背景信息都保存到项目的 `docs/ai/context/` 目录
- 进行修改、架构设计、技术选型时同步更新或新建文档
- 如果项目没有 `docs/ai/context/` 目录，先询问是否创建
- `docs/ai/context/` 目录内的内容已经被 git 全局忽略，你 MUST DO: 不要把其添加进 stage
