# 命令

按下 `.` 打开快速命令栏。句点已经填好，接着输入命令，按 Enter 执行。想连续输入多条命令，可以按 `/` 打开常驻控制台。下文以 `.` 为例，换成 `/` 也可以。

## 快速上手

假设你正在编辑《8bit Voyager》，想给第 17 至 24 小节写一段 GIGA 谱面。

1. 打开带音频和 Timing 的工程，确认已经[配好 Dynaria](dynaria.md)。
2. 按 `.`，输入 `dyn`，按 Tab 补成 `.dynaria `。
3. 输入 `17 25 14.5 giga midi`，按 Enter。生成期间请暂停手工编辑。
4. 右下角显示生成的音符数和用时后，试听这一段。不满意可以按一次 Ctrl+Z 撤销整次替换。
5. 想把同时押限制为两个，可以输入 `.dynaria repeat max_chord=2`。

### 输入提示

输入栏正上方会列出与当前输入匹配的候选，白字是当前项，灰字是其他候选。行内光标后的灰字是补全预览，按 Enter 时只执行已经输入的文字。

| 按键 | 作用 |
| --- | --- |
| ↓ / ↑ | 在候选中移动。超过六项时列表随选择滚动。 |
| Tab | 填入当前项。普通参数后自动补空格，`=` 和表达式标识符后可直接继续输入。 |
| Shift+Tab | 往前选择一项。 |
| ↑ / ↓ | 刚打开命令栏时按 ↑ 调出上一条命令，之后用 ↑ / ↓ 翻阅历史。修改内容后恢复候选导航。 |
| Enter / Ctrl+Enter | 执行命令。快速命令成功后通常自动关闭，帮助和状态等输出会留在控制台。Ctrl+Enter 执行后关闭。 |
| Esc | 关闭控制台。 |

补全也适用于[已有的编辑命令](https://dyn.iorinn.moe/guide/advanced-edit.html#命令)及缩写。下面用行尾注释说明补全效果。

```text
.w                 // 输入空格后列出常用宽度。也可以直接写 .w1.5
.lin 8             // 输入空格后仍可选 slide、tap 或负数间隔
.cub slide         // 输入空格后可继续填细分和间隔
.snap ne           // 可补成 nearest
.e wid=cl          // 可补成 wid=clamp(，保留已经输入的 wid=
```

![输入 .lin 8 和空格后，音符类型候选紧贴当前参数位置](images/commands-curve.png)

数字候选只是例子，可以填写其他合法值。紧凑写法只接一个数字，例如 `.lin8`。需要更多参数时请写成 `.lin 8 tap`。使用 `.help` 查看当前版本注册的命令，使用 `.help snap` 查看一条命令的说明。

### 键盘编辑

光标可以停在命令中间。例如在 `.dynaria 17 25 14.5 gi midi` 的 `gi` 后按 Tab，会补成 `giga`，后面的 `midi` 会保留。

| 按键 | 作用 |
| --- | --- |
| ← / →、Home / End | 移动一个字符、跳到行首或行尾 |
| Ctrl+← / → | 按参数移动，双引号内的空格不拆分参数 |
| Shift 配合上述移动键 | 扩展或缩小选区 |
| Ctrl+A / C / X / V | 全选、复制、剪切、在光标处粘贴或替换选区 |
| Backspace / Delete | 删除选区或前一个、后一个字符 |
| Ctrl+Backspace / Ctrl+Delete | 向前、向后删除到参数边界 |
| Ctrl+Z / Ctrl+Y | 撤销、重做当前命令行里的文字修改 |

按 Enter 后，控制台解析或参数检查失败会保留原命令。部分拼写错误会选中出错的参数名，并提示相近的拼写。Ctrl+Enter 仍然强制关闭。已提交到后台的任务如果稍后失败，按 ↑ 可以找回原命令。

关闭控制台再按 Ctrl+Z 才会撤销谱面编辑。命令行历史只保存在内存中，退出 DyNode 后清空。

### 语法表示

命令的各段用空格分隔。下文的语法行使用以下记法。示例中 `//` 后面的文字是注释，输入命令时请省略。

| 记法 | 含义 |
| --- | --- |
| `midi` | 原样输入的字面量。 |
| `<定数>` | 换成实际值，例如 `14.5`。 |
| `@<名称>` | 保留 `@`，例如 `@intro`。 |
| `(start\|status\|stop)` | 必选其中一项。 |
| `[<选项组>]` | 可省略整个选项组。 |
| `[advanced\|preset]` | 可以不填，也可以选其中一个。 |

尖括号、圆括号、方括号和分隔用的竖线都不用输入。可选部分放在命令末尾。`<选项组>` 表示一个或多个以空格分隔的选项，顺序自由。同一个设置出现多次时，最后一次生效。

## Dynaria 选段生成

### 按小节或时间生成

```text
.dynaria <起始小节> <结束小节> (<定数>|@<名称>) [<选项组>]
.dynaria ms <起始毫秒> <结束毫秒> (<定数>|@<名称>) [<选项组>]
```

小节从 **1** 开始，可以带小数。两种范围都包含起点，排除终点。毫秒从音频开头算起，已经包含工程偏移。DyNode 使用当前工程的 Timing 和侧板类型，无需另外填写 BPM、偏移或每小节拍数。

```text
.dynaria 17 25 14.5
.dynaria 17 25 14.5 giga midi side_density=0.8
.dynaria 17 25 14.5 max_chord=2 triple_bias=-0.2
.dynaria ms 22397 32946 12 base
```

![输入 side_density 的首字母后，提示可选参数和数值范围](images/commands-dynaria.png)

以《8bit Voyager》示例工程的 182 BPM、4/4 拍、约 1298 ms 偏移计算，`17 25` 约对应音频的 22397 至 32946 ms。换了工程，请按新工程的 Timing 确定范围。

> **生成会直接替换区间内三面的音符。** 跨越边界的 HOLD 保留，与其冲突的新键会跳过。任务失败、取消或没有可写入的音符时保留原谱。成功后可用 Ctrl+Z 撤销、Ctrl+Y 重做。编辑器原来的自动保存设置仍然生效。

### 按选中音符生成与再次生成

```text
.dynaria sel [<生成设置>]
.dynaria repeat [<生成设置>]
```

- `sel` 根据当前选中的音符划出一整段时间。起点取最早的键头。最后一个短键或 CHAIN 算到下一条细分线，遇到更近的 Timing 点或音频末尾则在那里结束。HOLD 算到尾部，只选尾键也计入整条 HOLD。两种终点取较晚者。
- **选中的音符只决定时间范围。** 即使只选正面的两个键，中间没有选中的音符和左右侧板也在替换范围内。空白段请直接指定小节或毫秒。
- `repeat` 使用当前工程上次成功执行 `.dynaria` 时的绝对毫秒范围。撤销后仍可使用。改变 Timing 后如果想按新的小节线生成，请重新输入小节范围。

`<生成设置>` 可以填写定数或 `@预设名`，再加选项。单独填写定数会从默认设置开始。省略定数和预设时沿用上次成功的参数，也可以只填想改的选项。首次使用需要提供定数或预设。

```text
.dynaria sel 14.5 giga midi
.dynaria sel
.dynaria repeat
.dynaria repeat temperature=0.9 hold_boost=1.3
```

### 生成记录

```text
.dynaria history [#<编号>]
.dynaria repeat #<编号> [<生成设置>]
```

`.dynaria history` 列出当前工程最近 50 次成功的命令生成，包含编号、范围、定数、实际模型、写入音符数和用时。用 PageUp / PageDown 翻阅。输入 `#` 可选择编号。

```text
.dynaria history
.dynaria history #2
.dynaria repeat #2
.dynaria repeat #2 max_chord=2
```

`history #2` 查看第 2 次的参数，`repeat #2` 用当时的绝对时间和参数重新推理。单写 `repeat 2` 中的 2 表示定数。重跑成功会新增编号，旧记录不会改变。即使使用相同参数，新音符也可能与上次不同。想恢复原样请用谱面撤销或重做。

记录跟随当前打开的工程，关闭或切换工程后清空。取消、失败和撤销都不会增加编号。记录只保存设置和摘要，不能恢复已关闭的工程。跨工程复用参数请保存预设。特殊 Timing 仍需重新加 `confirm`。

### 选项组

`auto`、`base`、`giga` 选择模型。默认 `auto` 在定数达到 13.5 时使用 GIGA，否则使用通用模型。`midi` 会根据当前歌曲自动提取或复用 MIDI 特征，不能在这里指定外部 MIDI 或 osu! 文件。

范围应从首个 Timing 或之后开始，结束不能超过音频长度。跨 Timing 的区间会分段生成并一起写入。遇到非 4/4 拍或截断小节的确认提示时，检查范围后可在末尾加 `confirm`。模型按保持小节时长的等效四拍 BPM 生成，重音需要自行检查。**每次都需要单独确认**，预设和重复命令不会沿用 `confirm`。

高级参数写成 `参数名=值`，等号两边不要加空格。输入到 `=` 时可以看到范围或候选值。下表列出目前支持的参数，数值范围包含两端。

| 参数名 | 可以填写的值 | 作用 |
| --- | --- | --- |
| `difficulty` | 1 至 20 | 目标定数，也可以用 `difficulty=14.5` 覆盖预设定数 |
| `model` | `auto`、`base`、`giga` | 与直接写模型名相同 |
| `enable_midi` | `true`、`false` | `midi` 等同于 `enable_midi=true` |
| `density` | 0 至 60 | 目标密度，0 根据定数估计 |
| `side_density` | 0 至 4 | 侧板密度倍率 |
| `max_chord` | 整数 1 至 3 | 最大同时押数 |
| `max_fingers` | 整数 1 至 10 | 手指数限制 |
| `temperature` | 0.01 至 5 | 采样温度 |
| `chord_bias`、`triple_bias` | −1 至 1 | 双押、三押偏好 |
| `hold_boost`、`chain_scale` | 0 至 5 | HOLD、CHAIN 倾向 |
| `cfg_scale` | 0 至 10 | 条件引导强度 |
| `threshold` | 0 至 1 | 正面采音阈值，0 自动校准 |
| `enable_critic` | `true`、`false` | 启用 Critic 校正 |
| `enable_chain_relief` | `true`、`false` | 启用 CHAIN 减压 |
| `crash_only` | `true`、`false` | 仅根据 Crash 镲声生成侧板 |
| `style`、`pattern` | 1 至 128 个字符 | 风格与排键标签，默认分别为 `AUTO`、`DEFAULT`。具体标签取决于模型，注意大小写，含空格时用双引号括起。 |

### 生成预设

```text
.dynaria preset save <名称>
.dynaria preset list
.dynaria preset (show|delete) <名称>
```

`save` 将本工程最近一次成功生成的设置写入 `config.json` 的 `dynariaPresets`，可以在其他工程中使用。同名会覆盖。名称区分大小写，允许 1 至 48 个英文字母、数字、下划线和短横线。管理预设时直接写名称，生成时才加 `@`。

```text
.dynaria preset save intro
.dynaria preset list
.dynaria preset show intro
.dynaria 25 33 @intro enable_midi=false
.dynaria sel @intro side_density=0.6
.dynaria preset delete intro
```

调用时追加的选项只影响这次生成。预设不保存歌曲、时间范围、选中的音符或 Timing 确认。想把调整后的设置存下来，等生成成功后再执行 `save`。

### 任务与帮助

```text
.dynaria (status|cancel|stop)
.dynaria help [advanced|preset]
```

`status` 显示当前任务或最近一次结果。`cancel` 取消运行中的任务并释放工作进程。`stop` 也能释放空闲进程，不会清空歌曲分析缓存。一个窗口一次只能运行一项任务。

直接输入 `.dynaria` 或 `.dynaria help` 查看用法。`.dynaria help advanced` 列出高级参数，`.dynaria help preset` 显示预设示例。

## MCP 共享当前工程

```text
.mcp (start|status|stop)
```

手动打开 Windows 版 DyNode 和要编辑的工程后，可以允许 [DyNode MCP](https://github.com/Jerry-1031/dynode-mcp) 连接这个窗口。只使用 `.dynaria` 时不用开启共享。

1. 输入 `.mcp start`，右下角会显示会话 ID。邀请在 5 分钟内有效，**首个连接成功的客户端可读写当前工程**。请只在信任本机程序和可访问该 MCP 服务的客户端时开放。
2. 输入 `.mcp status` 可以查看状态和 ID。多个窗口同时开放时，把目标 ID 告诉 Agent，让它用 `dynode_list_sessions` 查找，用 `dynode_attach` 连接，先核对曲名和 BPM。
3. 输入 `.mcp stop` 撤销邀请或断开已连接的客户端，当前窗口保持打开。切换或关闭工程也会撤销共享。

五分钟是等待连接的时限。连接成功后可以继续编辑。共享窗口中 Agent 无法新建或打开另一个工程。断开时会取消该连接尚未完成的生成，手动发起的生成继续运行。已经写入的修改会保留，可以在编辑器里撤销。

MCP 自己启动的独立窗口由客户端管理，只能用 `.mcp status` 查看状态，不需要执行 `.mcp start`。
