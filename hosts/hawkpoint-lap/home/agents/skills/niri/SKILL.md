---
name: niri
description: 在 Niri 桌面定位、聚焦或移动窗口，管理工作区和显示器，配合 wayland-mcp 操作原生应用并验证结果。适用于多屏混合缩放和焦点排查。纯网页操作优先使用浏览器工具。
---

# Niri 桌面操作

## 定位窗口

在目标图形会话中运行 `niri msg`。先用 `niri msg -j windows` 查找目标，按 `app_id`、标题和 PID 区分同名窗口。需要确认窗口在哪块屏幕时，按工作区 ID 关联输出：

```bash
niri msg -j workspaces | jq --slurpfile windows <(niri msg -j windows) '
  .[] as $ws | $windows[0][] | select(.workspace_id == $ws.id) |
  {id, app_id, title, is_focused, output: $ws.output, workspace: $ws.idx}'
```

只读检查时保留当前焦点。按任务选择操作，把变量替换成刚查到的值。工作区参数使用当前索引或名称，`workspace_id` 只用于关联。

```bash
niri msg action focus-window --id "$id"
niri msg action move-window-to-monitor --id "$id" "$output"
niri msg action move-window-to-workspace --window-id "$id" --focus false "$workspace"
```

移动后重新查询窗口和工作区。输入前用 `niri msg -j focused-window` 核对 ID。切换窗口或工作区后等滚动结束再定位控件。

## 操作应用

- 通过 wayland-mcp 的 `desktop_info` 确认当前目标和屏幕布局。宿主机的 `niri msg` 只操作宿主会话。在嵌套桌面中保持 MCP 的沙盒目标。
- 用 `a11y_find` 查找控件，通过 `a11y_act` 或 `a11y_set_value` 操作。控件树缺失时，按输出截图定位。内置 OCR 仅覆盖拉丁文字，中文界面可直接看截图。
- 在同一 MCP 连接中，把截图的 `shot_id`、`space: "screenshot"` 和图中像素坐标一起传给点击工具。窗口移动、缩放或界面变化后重新截图。
- 单次 CLI 调用之间不能复用 `shot_id`。按截图返回的 `transform` 将像素映射到逻辑坐标，计入裁剪区域原点和预览缩放，再用 `space: "logical"`。用 `wayland-mcp prime` 查看公式。
- 输入中文可用 `type_text` 的 `paste` 模式。用控件值或操作后的截图确认结果。遇到超时先检查界面，避免重复输入或提交。

连接失败时，运行 `wayland-mcp doctor`，核对当前进程的 `WAYLAND_DISPLAY`、`XDG_RUNTIME_DIR`、`NIRI_SOCKET` 和 `DBUS_SESSION_BUS_ADDRESS`。用 `wayland-mcp tools <名称>` 查工具参数。
