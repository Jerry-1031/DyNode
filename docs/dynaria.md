**本文档由 LLM 生成，仅供参考；待重写。**

# 用 Dynaria 生成 DyNode 选段

## 开始使用

此功能适用于 Windows 版 DyNode。手工制谱无需安装 Python。自动生成需要本机有 [Dynaria](https://github.com/PurpleDuck810/Dynaria) 的公共 Python API（从 `4011345` 起），以及已准备好的模型、分轨和 MERT 环境。建议使用 Python 3.11，并先在该环境里完成一次整曲推理。MIDI 选项还需要 Basic Pitch。

## 启动页设置

在启动页右侧，点击 **Language 下方的「Dynaria 设置」**。未找到可用环境时，启动页会提示手动配置，仍可正常打开工程和手工制谱。启动时只检查路径，点击「检查运行环境」或开始生成才启动 Python。仅选择可信的本地代码、解释器和权重。

三个路径都可以留空，也可以点「浏览…」或直接输入绝对路径。以这套布局为例，解压后无需修改系统 PATH。

```text
父目录/
  DyNode/
    DyNode.exe
    DyCore.dll
    dynaria_worker.py
    ...
  Dynaria/
    .venv/Scripts/python.exe
    src/inference.py
    models/
    ...
```

| 设置 | 默认行为 |
| --- | --- |
| Dynaria 目录 | 先找 `DyNode.exe` 所在目录内带解释器和 `src/inference.py` 的 `Dynaria`，再找与编辑器目录并列的 `Dynaria`。手动选择时请选包含 `src` 的根目录。 |
| Python 解释器 | 先找 Dynaria 下的 `.venv/Scripts/python.exe`，再找 `python/python.exe`。其他虚拟环境请直接选择对应的 `python.exe`。 |
| 歌曲分析缓存目录 | 默认使用 Dynaria 下的 `workspace_cache`。自定义时选一个可写的目录，歌曲子目录由程序创建。 |
| 推理设备 | 自动交给 Dynaria 选择，也可指定 CUDA 或 CPU。 |
| 空闲释放 | 默认 5 分钟，允许 1 至 120 分钟。仅释放后台进程和驻留模型，磁盘缓存继续保留。 |

点「检查运行环境」会用当前填写的路径导入 Dynaria，显示 Dynaria 版本（如提供）、Python、PyTorch、显卡和模型文件信息，并试写缓存目录。检查不执行整曲推理，也不安装依赖。工作进程默认使用 `HF_HUB_OFFLINE=1`，MERT 需要提前下载。自定义 Hugging Face 模型缓存请设置 `HF_HOME`，它和歌曲缓存相互独立。

点「保存」后立即生效，设置写入 `DyNode.exe` 旁边已有的 `config.json`。旧版配置缺少此项时自动使用默认值。「恢复自动识别」会清空手动路径，设备和空闲时间也会恢复默认，点「保存」后才生效。以下仅展示对应字段，请保留其他配置。

```json
{
  "dynaria": {
    "root": "",
    "python": "",
    "cache": "",
    "device": "auto",
    "idleMinutes": 5
  }
}
```

例如希望把歌曲缓存放在其他盘，只需将 `cache` 设为 `"E:/DynariaCache"`。启动前设置的环境变量 `DYNARIA_ROOT`、`DYNARIA_PYTHON`、`DYNARIA_CACHE` 分别优先于对应的编辑器设置。受环境变量控制的输入框会锁定，移除环境变量并重启后可再次编辑。

## 歌曲缓存

默认和 Dynaria WebUI 共用 `workspace_cache/song_<音频文件 MD5 的前 12 位>/`。相同文件换目录、换工程、换难度或重启编辑器，仍能复用同一份分析结果。重新编码或修改文件标签可能产生新的缓存。自定义路径只影响 DyNode 发起的任务，不会改写 WebUI 设置，也不会迁移或删除原缓存。

- `stems/` 保存四条分轨，`mert_v2.npz` 保存音频特征。开启自动 MIDI 提取时可补充 `midi.npz`。这些文件默认不会写到歌曲或谱面目录。
- 生成过程先使用私有临时目录，分段处理完成后再校验并写入共享缓存。已有可用文件会复用。选段音符依然按当前参数生成，撤销谱面编辑不删除歌曲缓存。
- 磁盘缓存不会随空闲超时自动清理。需要释放空间时，先关闭相关编辑器和 WebUI，确认目录内没有要保留的其他文件，再移除对应的歌曲缓存。下次使用会重新分析。

## 编辑器命令

完整语法、自动补全、选区、生成预设和窗口共享的用法见[命令指南](commands.md)。

打开带音频和 Timing 的工程，按句点键进入单次命令模式。句点会自动出现，在其后输入其余内容并按 Enter。斜杠可打开常驻命令栏。

| 示例 | 行为 |
| --- | --- |
| `.dynaria 17 25 14.5` | 生成第 17 至 24 小节，目标定数 14.5，按定数自动选模型 |
| `.dynaria 17 25 14.5 giga midi` | 强制 GIGA 模型，开启自动 MIDI 提取 |
| `.dynaria ms 22397 32946 12 base` | 按绝对音频毫秒选段，强制通用模型 |
| `.dyn span 14.5` | 用选中的音符确定时间范围，替换这一段三面全部音符，包括未选中的键 |
| `.dynaria status` | 查看当前任务或最近一次结果 |
| `.dynaria cancel` | 取消写回并保留已加载的模型，后台在下一次进度回调时停止当前任务 |
| `.dynaria stop` | 立即释放工作进程，运行中的任务也会取消 |

小节从 1 开始，时间和小节都采用左闭右开区间。自动选模的分界定数为 13.5。省略 `midi` 时默认关闭自动 MIDI。请在生成期间暂停手工编辑，尤其不要改动选段内的音符。处理过程中切换工程、改变音频路径、改变侧板或相关 Timing 会使任务失效。

推荐搭配 [Dynaria v1.2.1](https://github.com/PurpleDuck810/Dynaria/tree/v1.2.1)。当等效四拍 BPM 低于 70 或高于 280 时，该版本默认在推理期间按 2 的整数次幂折算速度，输出时还原小节坐标。工程的 Timing、选段范围和音频偏移保持不变。需要保留原速推理时，使用 `.dynaria 17 25 14.5 auto_fold_extreme_bpm=false`。较早的公共 API 仍可使用，显式开启折算需要 v1.2.1 或更高版本。

编辑器按当前 Timing 的实际小节时长计算等效四拍 BPM。跨越多个 Timing 时按分段的绝对时间生成，各段完成后一起写入。遇到非 4/4 或截断小节时需在命令末尾明确追加 `confirm`。等效 BPM 保留小节长度，复杂拍号下的重音和排键仍需要人工检查。范围应从首个 Timing 开始或更晚，结束不得超过音频长度。

生成完成后直接替换选段。跨越边界的原有 Hold 保留，与它们冲突的新音符跳过。内部 SUB 尾键随 Hold 成对处理。没有可写入的音符、校验失败或取消时保留原谱。按一次 Ctrl+Z 可还原整次替换，Ctrl+Y 可重做。生成不会自动另存工程，编辑器原有的自动保存设置仍然生效。

## 让 Agent 操作当前窗口

使用带有下列工具的 [dynode-mcp](https://github.com/Jerry-1031/dynode-mcp)。手动启动 DyNode 并打开工程后，在编辑器命令栏输入以下命令。

| 命令 | 行为 |
| --- | --- |
| `.mcp start` | 开放当前工程 5 分钟，显示本次会话 ID。首个成功连接的客户端获得读写权限。 |
| `.mcp` 或 `.mcp status` | 查看未开放、等待连接、已连接三种状态及可用的会话 ID。 |
| `.mcp stop` | 立即撤销开放或断开连接，保留当前窗口和已经写入的谱面。 |

例如，输入 `.mcp start` 后对 Agent 说「连接我刚开放的 DyNode 窗口，先核对歌曲和 BPM。用 GIGA 14.5、自动 MIDI 重写第 17 到 24 小节，完成后让我检查，先别另存」。有多个窗口时，用 `.mcp status` 显示的 ID 指明目标。等待连接期间请只运行可信的 MCP 客户端。共享同一 Windows 账户的程序和能访问该 MCP 服务的客户端均可能发起连接。

Agent 通过 `dynode_list_sessions` 找到窗口，使用 `dynode_attach` 连接。在共享窗口中不能通过 MCP 打开其他工程或新建谱面。关闭或切换工程会撤销连接。连接异常丢失后，Agent 需要显式调用 `dynode_detach` 回到独立模式。重新共享需要再次输入 `.mcp start`。

共享窗口保留编辑器原有的自动保存设置。断开时取消该连接尚未完成的 Dynaria 任务。已经完成的修改会留在撤销历史里，按一次 Ctrl+Z 可还原最近一次生成。手动发起的生成不随连接断开而取消。

使用独立模式时，MCP 按需启动自己的窗口，无需输入 `.mcp start`。使用支持 Dynaria 的新版 DyNode 构建，启动配置中的 `DYNODE_EXECUTABLE` 应指向此版本。更新 MCP 后请重新连接客户端，让它重新获取工具列表。

## 让 Agent 分析音乐

使用同一版本的 DyNode 和 dynode-mcp。打开带音频的谱面后，可以让 Agent 先做一次只读分析。例如「看看第 17 到 24 小节，比较前后四小节的密度和配键，听听鼓和 Bass，检查工程 BPM，不要写谱」。

- `dynode_get_context` 汇总工程、Timing、三面音符、侧板、NPS、同时押和跨界 Hold。这个工具不依赖 Dynaria。
- `dynode_dynaria_environment` 检查环境，`dynode_dynaria_cache_info` 查看当前歌曲缓存。缺少特征时用 `dynode_dynaria_prepare_audio`，需要自动转录就加 `enable_midi: true`。
- `dynode_dynaria_preview_stem` 可试听鼓、Bass、人声或其他乐器，每次最多 60 秒。`dynode_dynaria_get_midi` 按选段读取自动转录的音高、起止时间和振幅。自动转录只作参考。
- `dynode_dynaria_estimate_timing` 默认估算全曲 BPM 和拍网格相位，缺少缓存会先准备音频。只估 BPM 可传 `bpmOnly: true`。结果会标记与当前工程首个 BPM 的差异及可能的倍速关系。网格相位不能确定首个强拍，变速谱面还需逐段检查。
- 准备音频和估算 Timing 使用与生成相同的状态和取消工具。前两者只分析，不改谱。任务完成后可用 `dynode_dynaria_release` 主动释放驻留模型。

## 给集成开发者

下列操作是编辑器本地桥接协议的 action。它们通过已有私有会话目录传输，外层 MCP 工具注册独立维护。原生控制台也使用同一套任务接口。

```json
{
  "action": "dynaria_submit",
  "args": {
    "from": 17,
    "to": 25,
    "options": {
      "model": "giga",
      "difficulty": 14.5,
      "enable_midi": true,
      "side_density": 1,
      "chord_bias": -0.05,
      "triple_bias": -0.10
    }
  }
}
```

- `dynaria_submit` 立即返回 `jobId` 和绝对毫秒边界。范围二选一，传 `from/to` 小节或 `fromMs/toMs` 毫秒。可选 `confirmTiming: true`。允许的模型选项见 [generation_options](../datafiles/dynaria_worker.py)，其他参数由当前工程提供。
- `dynaria_analyze` 接收 `kind` 为 `prepare` 或 `timing` 的任务，结果在 `analysis` 中。短查询 `dynaria_query` 支持 `environment/cache/stem/midi`，通过同一工作进程异步答复并保留上一次任务结果。`context` 采集同一帧的工程与键头数据，统计由 MCP 服务完成。
- `dynaria_status` 和 `dynaria_cancel` 接收 `{"jobId":"..."}`。每个编辑器只运行一个任务，并保留最后一次任务的状态。状态包括 `running`、`completed`、`cancelled` 和 `failed`。只有编辑器完成写入后才会返回 `completed`。可从 `edit` 获取新增、删除、受保护和跳过数量。
- `replace_range` 直接接收相同的范围以及非空 `notes` 数组。音符使用 dynaria-dynode-v1 的 `face`、`type`、`pos`（中心）、`width`（完整宽度）、`time_ms` 和 `duration_ms`。普通键和滑键的持续时间填 0。用绝对时间在全曲定位，勿再次叠加偏移。

首次生成按需启动隐藏的本地进程。每个编辑器有独立的临时目录和 Windows Job Object。`cacheHit` 表示已复用歌曲的分轨和 MERT 特征，仍可能需要补提 MIDI。`modelHit` 表示复用了工作进程中已加载的模型。进程按设置的空闲时间释放，单任务超时 30 分钟。整个流程无需启动 WebUI、HTTP 服务或 MCP 客户端。

## 验证

先构建 DyCore 与 Windows VM 包，确保发布目录包含 `dynaria_worker.py`。以下命令仅使用临时工程。基础测试无需 Dynaria，集成测试的 .dyn 需能从临时目录解析音频路径（推荐绝对路径）。变拍测试使用 20 至 28 秒内有明显节奏的歌曲。

```powershell
python tests/dynaria_bridge.py "C:/path/to/DyNode.exe"
python tests/dynaria_bridge.py "C:/path/to/DyNode.exe" --chart "C:/path/to/chart.dyn" --bars 17 25 --timing-audio "C:/path/to/audio.mp3"
python tests/dynaria_bridge.py "C:/path/to/DyNode.exe" --chart "C:/path/to/chart.dyn" --test-cache
```

`--test-cache` 使用带中文和空格的临时缓存目录，首次会重新分轨。测试会释放工作进程后再生成一次，检查四轨、MERT 和 MIDI 文件的大小和修改时间是否保持不变。
