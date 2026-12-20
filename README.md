# Voice Muse

**指给它看，说给它听。** Show it. Say it. Done.

macOS 菜单栏小工具：定住屏幕，边画编号标记边说话，它按时间把话配到标记上，
把截图和文字一起贴进 AI 对话框。AI 因此知道“这里”是哪。

*A macOS menu bar app: freeze the screen, draw numbered marks while you talk, and paste the
annotated screenshot plus the matching words into your AI chat. The interface is in Chinese.*

<img src="docs/panel.png" alt="菜单栏面板" width="320">

下面是一张输出示例（`mark.png`），同时会生成逐条对应的文字：

<img src="docs/example.png" alt="带编号标记的截图" width="640">

## 安装

需要 macOS 26 和 Xcode Command Line Tools（`xcode-select --install`）。

```sh
git clone https://github.com/zhenq-zq/voice-muse.git && cd voice-muse
scripts/build.sh
open "dist/Voice Muse.app"
```

菜单栏出现图标即可。点图标弹出面板：开始标记、上次结果、设置和权限。
不装进 /Applications；开机自启默认关，在面板里打开。

## 用法

1. 停在要说的页面（PPT、网页都行）
2. 单击 **右⌘**（备用 **⌃⌥A**）：屏幕定住
3. 先启动你的语音输入法（胶囊圆点变红），再边说边标（标记不会打断语音）。
   **语音软件没开麦时画不了**，胶囊会提示先开启。
   **F1** 框、**F2** 箭头、**F3** 画笔；框模式下 **⇧ + 拖** = 箭头。单击不出标记。
   也可以把指针停在工具条图标上直接换，不用点
   顶部胶囊和工具条一起拖动，双击归位
4. 再单击右⌘：贴进最近用过的 AI 对话框（不会替你发送）。**Esc** 取消
   还没启动语音时再单击右⌘：直接取消，不截图、不粘贴
   结束后胶囊显示“文本接收中”，最多等待 2.5 秒，未收到即改用本机识别

右下角悬浮卡：点进任意输入框再点“粘贴到当前输入框”；缩略图可直接拖走。
只自动贴 AI 应用、终端和常用聊天软件（聊天软件需从它里面开始标记），不会贴进 PPT 或网页；
名单、停留时间、触发键都在面板里改。语音软件没打出字时，自动改用本机识别。

### 语音输入法和快捷键

- 语音输入法任选，用自己习惯的那个；它的说话快捷键按自己的习惯设置。
- 示例（豆包）：点一下 **Option** 开始说话，说完再点一下。
- Voice Muse 的开始/结束键默认右⌘，可在面板“标记快捷键”里换成右⌥或右⌃，立即生效；备用键 ⌃⌥A 固定不变。
- 输入法的快捷键不要和触发键设成同一个：标记时单击触发键就会结束标记。
- 输入法用 Option 以外的键时，先结束语音、等字出来，再单击触发键。
- 出问题时看 `~/.voicemuse/log.txt`：记录开麦、关麦、被拒的标记、等字时长，不记说话内容。

## 要授的权限（自己点）

| 权限 | 用途 |
|---|---|
| 屏幕录制 | 定住屏幕（授完需退出重开） |
| 麦克风 | 只在语音软件录音时跟着录，给它打的字对时间 |
| 辅助功能 | 右⌘ 单击、自动粘贴、接管标记时的点击、读出被标记窗口的文件路径或网址 |

没授辅助功能时：用 ⌃⌥A，结束后手动 ⌘V。
没有签名证书时是 ad-hoc 签名：**每次重新构建，权限会失效**，需在系统设置里删掉
Voice Muse 再重新添加。在“钥匙串访问”里建一个自签名的代码签名证书，再设
`VOICEMUSE_SIGN_IDENTITY=<证书名>` 构建，可避免这一步。

## 角色背景（可选）

面板可以按应用换一个带动态背景的角色。**仓库不附带任何立绘**，没有图时就是素色面板。
把你有权使用的透明底 PNG（竖版全身，约 900×1600）放到
`~/.voicemuse/characters/`，文件名是下面之一：

`orca` `claude` `gpt` `gemini` `deepseek` `kimi` `doubao` `qwen`

然后在面板“自动粘贴应用”里选中对应的应用，或保持“跟随当前应用”。
悬浮卡上的小人读 `characters/<名字>-q/` 里的 `1.png`、`2.png`、`3.png`（待机、笑、欢呼）。
各应用名称与商标归其所有者，本项目与它们没有关联。

## 隐私

- 本机识别模型首次使用时从 Apple 下载一次；录音不上传，用完即删。
- 结果保存在 `~/.voicemuse/sessions/<时间>/`（`mark.png`、`mark.md`、`session.json`），
  默认 30 天后移到废纸篓（可改 7 天或永久）。
- 发出的文字里带被标记窗口的应用名、文件路径或网址，发送前可在对话框里删改。
- 本应用自己不联网发送内容；截图只会进你粘贴到的那个对话框。
  你的语音软件走它自己的服务。

## 开发

```sh
scripts/build.sh   # 构建
scripts/test.sh    # 测试
```

## 版本

当前版本 **1.1.0**。更新内容见 [CHANGELOG.md](CHANGELOG.md) 与
[Releases](https://github.com/zhenq-zq/voice-muse/releases)。

版本号为 `主版本.次版本.修订号`，标签带 `v` 前缀：小更新递增修订号（1.1.1），
阶段性大功能递增次版本号（1.2.0）。每个版本发一个 GitHub Release，当前版标 Latest，
测试版标 Pre-release。`v0.1.1`、`v0.2.0` 是早期标签，保留不动。

## 许可证

[MIT](LICENSE)
