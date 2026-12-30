# 用 Dynaria 生成 DyNode 选段

## 开始使用

此功能适用于 Windows 版 DyNode。手工制谱无需安装 Python。自动生成需要本机有 [Dynaria](https://github.com/PurpleDuck810/Dynaria) 的公共 Python API（从 `4011345` 起），以及已准备好的模型、分轨和 MERT 环境。建议使用 Python 3.11，并先在该环境里完成一次整曲推理。MIDI 选项还需要 Basic Pitch。

默认采用以下目录结构。仅使用可信的本地代码和权重。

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

也可在启动编辑器前设置环境变量 `DYNARIA_ROOT`（仓库绝对路径）和可选的 `DYNARIA_PYTHON`（解释器绝对路径）。在 IDE 或临时解压目录运行时，推荐显式指定前者。工作进程默认设置 `HF_HUB_OFFLINE=1`，请确保执行推理的用户能访问已缓存的模型。如使用自定义 Hugging Face 缓存，请设置对应的 `HF_HOME`。

## 编辑器命令

打开带音频和 Timing 的工程，按句点键进入单次命令模式。句点会自动出现，在其后输入其余内容并按 Enter。斜杠可打开常驻命令栏。

| 示例 | 行为 |
| --- | --- |
| `.dynaria 17 25 14.5` | 生成第 17 至 24 小节，目标定数 14.5，按定数自动选模型 |
| `.dynaria 17 25 14.5 giga midi` | 强制 GIGA 模型，开启自动 MIDI 提取 |
| `.dynaria ms 22397 32946 12 base` | 按绝对音频毫秒选段，强制通用模型 |
| `.dynaria status` | 查看当前任务或最近一次结果 |
| `.dynaria cancel` | 取消运行中的任务并释放工作进程 |
| `.dynaria stop` | 立即释放工作进程，运行中的任务也会取消 |

小节从 1 开始，时间和小节都采用左闭右开区间。自动选模的分界定数为 13.5。省略 `midi` 时默认关闭自动 MIDI。请在生成期间暂停手工编辑，尤其不要改动选段内的音符。处理过程中切换工程、改变音频路径、改变侧板或相关 Timing 会使任务失效。

编辑器按当前 Timing 的实际小节时长计算等效四拍 BPM。跨越多个 Timing 时按分段的绝对时间生成，各段完成后一起写入。遇到非 4/4 或截断小节时需在命令末尾明确追加 `confirm`。等效 BPM 保留小节长度，复杂拍号下的重音和排键仍需要人工检查。范围应从首个 Timing 开始或更晚，结束不得超过音频长度。

生成完成后直接替换选段。跨越边界的原有 Hold 保留，与它们冲突的新音符跳过。内部 SUB 尾键随 Hold 成对处理。没有可写入的音符、校验失败或取消时保留原谱。按一次 Ctrl+Z 可还原整次替换，Ctrl+Y 可重做。生成不会自动另存工程，编辑器原有的自动保存设置仍然生效。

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
- `dynaria_status` 和 `dynaria_cancel` 接收 `{"jobId":"..."}`。每个编辑器只运行一个任务，并保留最后一次任务的状态。状态包括 `running`、`completed`、`cancelled` 和 `failed`。只有编辑器完成写入后才会返回 `completed`。可从 `edit` 获取新增、删除、受保护和跳过数量。
- `replace_range` 直接接收相同的范围以及非空 `notes` 数组。音符使用 dynaria-dynode-v1 的 `face`、`type`、`pos`（中心）、`width`（完整宽度）、`time_ms` 和 `duration_ms`。普通键和滑键的持续时间填 0。用绝对时间在全曲定位，勿再次叠加偏移。

首次生成按需启动隐藏的本地进程。每个编辑器有独立的临时目录和 Windows Job Object。任务间可复用相同模型和特征，已有 WebUI 缓存以只读方式使用。空闲 5 分钟后自动释放，单任务超时 30 分钟。整个流程无需启动 WebUI、HTTP 服务或 MCP 客户端。

## 验证

先构建 DyCore 与 Windows VM 包，确保发布目录包含 `dynaria_worker.py`。以下命令仅使用临时工程。基础测试无需 Dynaria，集成测试的 .dyn 需能从临时目录解析音频路径（推荐绝对路径）。变拍测试使用 20 至 28 秒内有明显节奏的歌曲。

```powershell
python tests/dynaria_bridge.py "C:/path/to/DyNode.exe"
python tests/dynaria_bridge.py "C:/path/to/DyNode.exe" --chart "C:/path/to/chart.dyn" --bars 17 25 --timing-audio "C:/path/to/audio.mp3"
```
