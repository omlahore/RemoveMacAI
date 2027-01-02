# RemoveMacAI

[English](README.md) | 简体中文

关闭 Mac 上的 Apple Intelligence，并删除它下载的模型。每项更改在执行前都会先列给你看。设置可以恢复。清理储存空间时，快照和不可用的模拟器会立即删除，不会移到废纸篓。应用免费、开源，界面支持简体中文。

<p align="center">
  <a href="https://github.com/omlahore/RemoveMacAI/releases/latest/download/RemoveMacAI.zip"><img src="docs/download.svg" alt="下载 Mac 版" width="236" height="56"></a>
</p>

## 安装

### 应用

从[最新版本](https://github.com/omlahore/RemoveMacAI/releases/latest)下载 `RemoveMacAI.zip`，解压后把 RemoveMacAI 拖到“应用程序”。应用已经过 Apple 公证，第一次打开时点击一次“打开”即可。

也可以在“终端”里运行下面这行，它会下载最新版本、核对 SHA-256 校验和并打开应用。如果你的网络连不上 raw.githubusercontent.com，请改用上面的 zip。

```sh
curl -fsSL https://raw.githubusercontent.com/omlahore/RemoveMacAI/main/install.sh | bash -s app
```

### 命令行

```sh
brew install --cask removemacai
```

使用 Homebrew 安装会同时提供应用和 `removemacai` 命令。如果你是从 zip 安装的应用，可以选择“RemoveMacAI” › “安装命令行工具…”来安装 `removemacai` 命令。

## 使用

打开应用，点击“关闭 Apple Intelligence…”，查看更改列表，然后点击“应用”。macOS 会要求你在“系统设置” › “通用” › “设备管理”中安装一个描述文件，这一步只能由你自己点击。

想保留某项功能（例如写作工具或 Siri），在 Apple Intelligence 页面把它打开即可。保留的功能会保留它需要的模型，因此腾出的空间会少一些。

侧边栏还提供免费查看“知识图谱”和“关于你的记录”统计；点击“显示更多工具”后，可关闭分析数据和个性化广告、减少弹窗、调整访达和程序坞、关闭其他应用的后台项目、清理磁盘空间。

常用命令：

| 命令 | 作用 |
|---|---|
| `removemacai` | 显示 Apple Intelligence 的状态，然后将其关闭 |
| `removemacai status` | 显示每项功能的状态和模型大小 |
| `removemacai saved [--names]` | 只读统计 macOS 为提供建议而保存的名称、话题、地点及来源应用 |
| `removemacai scan [--json]` | 只读检查模型文件、下载限制和订阅客户端，可输出 JSON |
| `removemacai off --keep writing-tools` | 关闭 Apple Intelligence，但保留写作工具 |
| `removemacai on` | 重新打开 Apple Intelligence |
| `removemacai revert` | 撤销 RemoveMacAI 所做的全部更改 |

## 常见问题

**macOS 更新后会恢复原样吗？**
描述文件在更新后仍然有效。如果更新重置了其他设置，RemoveMacAI 会显示哪些设置没有应用，你可以重新应用。

**macOS 更新下载到一半停住了。**
RemoveMacAI 1.3.3 及更早版本安装的描述文件会导致这个问题：macOS 会反复重试被阻止的模型，在 Mac 保持唤醒的情况下大约持续 2 小时，之后才会安装更新（[#109](https://github.com/omlahore/RemoveMacAI/issues/109)）。请先更新到最新版本，并在更新 macOS 前至少 3 小时安装新的描述文件。已经开始的下载会继续重试旧地址，直到超时，重新启动也不会中断它。

**删除模型后，“储存空间”里仍然显示 Apple Intelligence。**
macOS 会按自己的安排删除这些文件，所以“储存空间”可能在一段时间内仍把它们计算在内。

**听写还能用吗？**
可以。听写是单独的设置，它的语音模型不会被删除。

**RemoveMacAI 会联网吗？**
它不收集使用统计。点击“检查更新…”或开启每周检查后，它会向 GitHub 查询最新版本号；如果你随后选择“安装并重新打开”，它会从 GitHub 下载新版本。激活 Pro 密钥时，它会把密钥和这台 Mac 的名称发送给 Polar；停用密钥和确认月度密钥也需要联网联系 Polar。Pro 的其他功能可以离线使用。

## RemoveMacAI Pro

以上功能全部免费。Pro 会停止并清空个人知识图谱（并在重启后保持停止）、在每次 macOS 更新后自动恢复被重置的设置，并在每个星期日把可以自行重建的文件移到废纸篓。一次性购买 49 美元，或每年 19 美元，或每月 2.99 美元，最多用于三台 Mac（Pro Team 每年 99 美元，最多用于十台 Mac）。[获取密钥](https://buy.polar.sh/polar_cl_Z54NOJc9JPvxDO9zsGYEZIzKMtxZ4jj2YU1KO1126Dd?utm_source=readme-zh)

## 系统要求

搭载 Apple 芯片的 Mac，运行 macOS 15.1 或更高版本。

## 卸载

在应用中点击“全部撤销”，或运行 `removemacai revert`，然后删除应用，或运行 `brew uninstall removemacai`。

更多内容（完整功能列表、MDM 部署、iPhone 和 iPad 描述文件、工作原理）请看[英文说明](README.md)。遇到问题可以在 [Issues](https://github.com/omlahore/RemoveMacAI/issues) 里用中文反馈。
