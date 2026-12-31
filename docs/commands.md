# 命令

按 `.` 打开快速命令栏，按 `/` 打开常驻控制台。起始符号已经填好，接着输入命令，按 Enter 执行。下文以 `.` 为例，换成 `/` 也可以。

## 快速上手

以生成第 17 至 24 小节为例，先打开带音频和 Timing 的工程，确认已经[配好 Dynaria](dynaria.md)。

1. 按 `.`，输入 `dyn`，按 Tab 补成 `.dynaria `。也可以直接用缩写 `.dyn`。
2. 接着输入 `17 25 15.5`，确认范围后按 Enter。**这会替换该范围内三面的音符。**
3. 生成期间请暂停手工编辑。右下角显示生成的音符数和用时后，试听这一段。
4. 如果不满意，按一次 Ctrl+Z 即可撤销整次替换（使用 `/` 常驻控制台时先按 Esc 关闭）。想保留原配置、把最大同时押数改成 2，可以执行 `.dynaria repeat max_chord=2`。

## 命令的语法表示

| 记法 | 含义 |
| --- | --- |
| `literal` | 按原样输入的字面量 |
| `<定数>` | 替换成实际值，如 `15.5` |
| `@<预设名>` | 保留前缀 `@`，如 `@intro` |
| `#<编号>` | 保留前缀 `#`，如 `#2` |
| `difficulty=<定数>` | 保留参数名和等号，如 `difficulty=15.5` |
| `(auto\|base\|giga)` | 必选其中一项 |
| `[<选项组>]` | 可以省略整个选项组 |
| `[advanced\|preset]` | 可以不填，也可以选其中一个 |

可选部分放在命令末尾。

## Dynaria 选段生成

### 按小节、时间或选区生成

```
.dynaria <范围> (<定数>|difficulty=<定数>|@<预设名>) [<选项组>]
```

`<范围>` 的可用写法：

```
<范围> ::= <起始小节线> <结束小节线>
         | ms <起始毫秒> <结束毫秒>
         | span
         | sel
```

小节线从 1 开始，支持小数（如 `17.5`）；毫秒从音频开头算起，已包含工程偏移。两种显式范围均包含起点、不含终点（例如第 17 至 24 小节写作 `17 25`），且须从首个 Timing 点或之后开始，终点不能超过音频长度。

选区用 `span` 或 `sel` 表示，二者等效，仅用选中音符确定时间范围：起点取最早选中音符的键头；终点取最晚位置，HOLD 算到尾部（只选尾键也计入整条 HOLD），普通键和 CHAIN 会顺延到下一条细分线（遇更近的 Timing 点或音频末尾则截断），以将末尾音符纳入区间。

范围后必须指定定数或预设。直接填写 `15.5` 和填写 `difficulty=15.5` 效果相同，都从默认配置开始。填写 `@intro` 则从已保存的预设开始。模型等选项写在后面。

使用例：

```
.dynaria 17 25 15.5    // 默认 auto，使用 GIGA 模型
.dynaria 17 25 15.5 midi side_density=0.8
.dynaria 17 25 15.5 max_chord=2 triple_bias=-0.2
.dynaria ms 22397 32946 12 base
.dynaria span 15.5 giga
```

![输入 side_density 的首字母后，提示可选参数和数值范围](images/commands-dynaria.png)

对空白段生成时，可以直接指定小节或毫秒范围，也可以在首尾各放一个 Note，选中二者后使用 `span`。

注意：**生成会替换区间内三面的音符，包括未选中的音符。** 跨越边界的 HOLD 会保留，与其冲突的新音符会跳过。任务失败、取消或没有可写入的音符时保留原谱。生成成功后可用 Ctrl+Z 撤销整次替换，Ctrl+Y 重做。

### 选项组

`<选项组>` 由一个或多个选项组成，用空格分隔，顺序自由。同一个设置出现多次时，最后一次生效。

| 选项 | 作用 |
| --- | --- |
| `auto` | 默认按定数选模型。定数达到 13.5 时使用 GIGA 模型，否则使用通用模型 |
| `base` | 使用通用模型 |
| `giga` | 使用 GIGA 模型 |
| `midi` | 从当前歌曲自动提取或复用 MIDI 特征，默认关闭 |
| `confirm` | 确认本次生成可使用等效四拍 BPM 处理特殊 Timing |

生成范围包含非 4/4 拍或被 Timing 点截断的小节时，先检查范围和拍号，再在命令末尾加 `confirm`。DyNode 会保持小节时长，生成后请检查重音和排键。遇到上述情况时，每次生成都要单独确认，预设和 `repeat` 都不会继承这项确认。

高级参数写成 `参数名=值`，等号两边不要加空格，可用参数及取值范围可能随 [Dynaria](https://github.com/PurpleDuck810/Dynaria) 版本更新而变化。

| 参数名 | 可以填写的值 | 作用 |
| --- | --- | --- |
| `difficulty` | 1 至 20 | 目标定数，也可以用 `difficulty=14.5` 覆盖预设定数 |
| `model` | `auto` / `base` / `giga` | 与直接写模型名相同 |
| `enable_midi` | `true` / `false` | `midi` 等同于 `enable_midi=true` |
| `density` | 0 至 60 | 目标密度，0 根据定数估计 |
| `side_density` | 0 至 4 | 侧板密度倍率 |
| `max_chord` | 整数 1 至 3 | 最大同时押数 |
| `max_fingers` | 整数 1 至 10 | 手指数限制 |
| `temperature` | 0.01 至 5 | 采样温度 |
| `chord_bias` / `triple_bias` | −1 至 1 | 双押 / 三押偏好 |
| `hold_boost` / `chain_scale` | 0 至 5 | HOLD / CHAIN 倾向 |
| `cfg_scale` | 0 至 10 | 条件引导强度 |
| `threshold` | 0 至 1 | 正面采音阈值，0 自动校准 |
| `enable_critic` | `true` / `false` | 启用 Critic 校正 |
| `enable_chain_relief` | `true` / `false` | 启用 CHAIN 减压 |
| `crash_only` | `true` / `false` | 仅根据 Crash 镲声生成侧板 |
| `style` / `pattern` | 1 至 128 个字符 | 风格与排键标签，默认分别为 `AUTO` / `DEFAULT`。具体标签取决于模型，注意大小写，含空格时用双引号括起。 |

要写双指谱，建议同时设置最大同时押数和手指数限制：`max_chord=2` 与 `max_fingers=2`。

当前版本的 Dynaria 在定数低于 11 时会把这两项限制都设为 2。定数达到 11 时，实际手指数限制取两项中的较大值。

### 生成记录

```
.dynaria history [#<编号>]
```

`history` 只查看记录，不会生成或修改谱面。省略编号时，列出当前工程最近 50 次成功的命令生成记录，包括编号、范围、定数、实际模型、写入音符数和用时。用 PageUp 和 PageDown 翻阅。输入 `#` 可选择编号，查看对应记录的详细参数。

使用例：

```
.dynaria history       // 查看最近 50 条生成记录
.dynaria history #2    // 查看编号为 #2 的记录
```

记录仅保存在当前工程的编辑会话中，关闭或切换工程后清空。失败或取消的任务不会新增记录，撤销谱面修改也不会删除记录。跨工程复用配置请保存预设。

### 重复生成

```
.dynaria repeat [<选项组>]
.dynaria repeat #<编号> [<选项组>]
```

`repeat` 沿用最近一次成功生成的时间范围和配置。指定 `#<编号>` 时，改用对应的记录。追加选项只覆盖指定的设置，其他参数保持不变。

使用例：

```
.dynaria repeat                       // 沿用上次的范围和配置
.dynaria repeat difficulty=15         // 只把定数改为 15
.dynaria repeat #2                    // 使用编号为 #2 的记录
.dynaria repeat #2 max_chord=2        // 沿用 #2 的配置，最大同时押数改为 2
.dynaria repeat #1 temperature=2      // 沿用 #1 的配置，采样温度改为 2
```

### 生成预设

```
.dynaria preset [list]
.dynaria preset (save|show|delete) (<预设名>|@<预设名>)
```

`save` 会把本工程最近一次成功执行 `.dynaria` 的生成设置写入 `config.json` 的 `dynariaPresets`，可以在其他工程中使用。同名预设会被覆盖。

预设名区分大小写，允许 1 至 48 个英文字母、数字、下划线和短横线。管理预设时可以省略前缀 `@`，例如 `intro` 和 `@intro` 等效。用预设生成时必须加 `@`。

使用例：

```
.dynaria preset save intro
.dynaria preset list
.dynaria preset show @intro
.dynaria 25 33 @intro enable_midi=false
.dynaria span @intro side_density=0.6
.dynaria preset delete intro
```

### 任务

```
.dynaria (status|cancel|stop)
```

`status` 显示当前任务或最近一次结果。

`cancel` 立即丢弃当前结果并保留工作进程及已加载的模型。后台计算在下一个进度回调处退出，立即重跑可能要等当前计算步骤结束。

`stop` 会直接结束进程，释放模型并取消运行中的任务。两者都不会清空已完成的歌曲分析缓存。一个窗口一次只能运行一项任务。

### 帮助

```
.dynaria help [advanced|preset]
```

输入 `.dynaria` 或 `.dynaria help` 查看用法。`.dynaria help advanced` 列出高级参数，`.dynaria help preset` 显示预设示例。

## MCP 共享当前工程

```
.mcp [start|status|stop]
```

手动打开 Windows 版 DyNode 和要编辑的工程后，可以允许 [DyNode MCP](https://github.com/Jerry-1031/dynode-mcp) 连接这个窗口。只使用 `.dynaria` 时不用开启共享。

1. 输入 `.mcp start`，控制台会保持打开，控制台和右下角都会显示会话 ID。邀请在 5 分钟内有效，**首个连接成功的客户端可读写当前工程**。请只在信任本机程序和可访问该 MCP 服务的客户端时开放。
2. 输入 `.mcp` 或 `.mcp status` 可以查看状态和 ID。多个窗口同时开放时，把目标 ID 告诉 Agent，让它用 `dynode_list_sessions` 查找，用 `dynode_attach` 连接，先核对曲名和 BPM。
3. 输入 `.mcp stop` 撤销邀请或断开已连接的客户端，当前窗口保持打开。切换或关闭工程也会撤销共享。

连接成功后可以继续编辑。共享窗口中 Agent 无法新建或打开另一个工程。断开时会取消该连接尚未完成的生成，手动发起的生成继续运行。已经写入的修改会保留，可以在编辑器里撤销。

MCP 自己启动的独立窗口由客户端管理，只能用 `.mcp` 或 `.mcp status` 查看状态，不需要执行 `.mcp start`。

## 按键与补全

| 按键 | 作用 |
| --- | --- |
| ↓ / ↑ | 在候选中移动，长按可连续移动。超过六项时列表随选择滚动。 |
| Tab / Shift+Tab | 填入当前项。普通参数后自动补空格，`=` 和表达式标识符后可直接继续输入。 |
| ↑ / ↓ | 在 `.` 或 `/` 后**直接按 ↑ 取回上条命令**，↓ 可退回原输入。先按 ↓ 浏览候选后，↑ 只在列表内移动。 |
| Enter / Ctrl+Enter | 执行命令。快速命令成功后通常自动关闭，帮助和状态等输出会留在控制台。Ctrl+Enter 执行后关闭。 |
| PageUp / PageDown、鼠标滚轮 | 翻阅控制台输出历史。 |
| Esc | 关闭控制台。 |

命令有误时，按 Enter 会保留输入，方便修改。常驻控制台执行成功后回到 `/`，可继续选命令。命令名、子命令和选项名忽略大小写。

灰字显示补全预览，按 Enter 只执行已经输入的内容。命令补全也适用于[已有的编辑命令](https://dyn.iorinn.moe/guide/advanced-edit.html#命令)及缩写。

```
.w                 // 输入空格后列出常用宽度。也可以直接写 .w1.5
.lin 8             // 输入空格后仍可选 slide、tap 或负数间隔
.cub slide         // 输入空格后可继续填细分和间隔
.snap ne           // 可补成 nearest
.e wid=cl          // 可补成 wid=clamp(，保留已经输入的 wid=
```

![输入 .lin 8 和空格后，音符类型候选紧贴当前参数位置](images/commands-curve.png)

### 键盘编辑

光标可以停在命令中间。例如在 `.dynaria 17 25 14.5 gi midi` 的 `gi` 后按 Tab，会补成 `giga`，后面的 `midi` 会保留。若光标正停在 `midi` 的 `m` 前，选 `giga` 再按 Tab 就会插入 `giga `，原参数也会保留。

| 按键 | 作用 |
| --- | --- |
| ← / →、Home / End | 移动一个字符、跳到行首或行尾 |
| Ctrl+← / Ctrl+→ | 按参数移动，双引号内的空格不拆分参数 |
| Shift 配合上述移动键 | 扩展或缩小选区 |
| Ctrl+A / Ctrl+C / Ctrl+X / Ctrl+V | 全选、复制、剪切、在光标处粘贴或替换选区 |
| Backspace / Delete | 删除选区或前一个、后一个字符 |
| Ctrl+Backspace / Ctrl+Delete | 向前、向后删除到参数边界 |
| Ctrl+Z / Ctrl+Y | 撤销、重做当前命令行里的文字修改 |

命令栏打开时，Ctrl+Z 和 Ctrl+Y 只影响输入的文字。关闭命令栏后，这两个快捷键才会撤销或重做谱面修改。
