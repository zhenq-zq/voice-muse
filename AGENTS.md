# Voice Muse

macOS 菜单栏小工具：定住屏幕 → 画编号标记 + 语音 → 按时间配对 → 截图和文字贴进 AI 对话框。
应用显示名 `Voice Muse`，仓库名 `voice-muse`（本机目录仍是 `voice-mark`）。

## 命令

- 构建：`scripts/build.sh` → `dist/Voice Muse.app`
- 测试：`scripts/test.sh`
- 免权限端到端：`.build/debug/VoiceMuse --process <png> <audio> <outdir> [kind:x1,y1,x2,y2,start,end ...]`
  （`VOICEMUSE_TYPED` 模拟输入法打出的文字）
- 启动但不弹授权框：加 `--no-prompts`

不要直接跑 `swift build/test`：本机 Command Line Tools 带一个过期的
`PackageDescription.private.swiftinterface`，`scripts/env.sh` 绕过它。

## 版本与发版

- 版本号 `MAJOR.MINOR.PATCH`，标签 `vMAJOR.MINOR.PATCH`：每次发版递增 PATCH，阶段性大功能递增
  MINOR（PATCH 归零）
- 发版时一起改：`scripts/Info.plist`（版本号，`CFBundleVersion` 加 1）、`CHANGELOG.md`、`README.md`
- 打带注释的标签，在 GitHub 建 Release 写更新说明：当前版标 Latest，测试版标 Pre-release；
  不附二进制。更新说明里没经真机验证的内容不写成已验证
- 已发布的标签和历史不移动、不删除、不强推

## 结构

- `Sources/VoiceMuseCore/` 纯逻辑（停顿检测、对时、配对、画标记、剪贴板），有测试
- `Sources/VoiceMuse/` 应用（热键、覆盖层、录音、转写、粘贴）；热键常量在 `Config.swift`

## 约定

- 零第三方依赖
- 文字以系统里装的输入法（如豆包）打出的为准；本机 SpeechAnalyzer 只对时间，没打字时才顶上
- 自动粘贴只进 AI 应用、终端和常用聊天软件（`ChatApps.swift`），其余靠用户点悬浮卡；\n  聊天软件只在从它里面开始标记时自动粘贴
- 标记时用 event tap 吞掉鼠标点击，避免打断输入法语音
- 只有语音软件开着麦时才能画（`VoiceGate`）；只按触发键不能标记，语音停了也不能画
- 触发键只按一次：结束后最多等语音软件文本 2.5 秒（`DictationWait`），之后用本机识别，
  任何情况下都不要求再按一次
- 吞点击的 tap 必须在 HID 层且排在语音软件前面（`MouseTap.swift`）：豆包在这一层听到点击，
  会丢掉还没提交的文字
- 顶部胶囊在屏幕顶部正中，工具条贴在右边，上沿对齐；两者一起拖
- 排查记录在 `~/.voicemuse/log.txt`，不记说话内容
- 换标记方式靠指针停在图标上（不用点、不用按键），点击和 F1–F3 仍可用
- 只做：标记（框/箭头/画笔）、语音、按时间配对。不做录屏、长截图、多颜色、回看编辑
- 发出的文字按固定模板（`Report.swift`）：按截图编号修改、截图位置、待改文件（第 N 页）、
  总体要求、①②③；没说话的标记并进下一句。不写框型、框旁的字
- 界面与模板文字用书面、简短的名词化表述，不用口语词和语气词；术语固定：语音输入、
  文本、粘贴、标记、识别
- 设置都在菜单栏图标弹出的面板里（`Panel.swift`），默认黑白，不另开设置窗口；\n  选了应用可换角色场景（`Stage.swift`），立绘放 `~/.voicemuse/characters/<id>.png`，不进仓库
- 没有角色的应用（终端、微信等）里面板和结果卡都回到原样，切换应用时卡片跟着换
- 结果卡上的 Q 版（`Mascot.swift`）读 `characters/<id>-q/*.png`（1 待机、2 偶尔笑、3 欢呼），
  没有的场景用 Claude 的；同样不进仓库。欢呼和背景的小物件每个角色一套（`Charm.swift`）
- 语音用使用者自己的语音软件（输入法，或靠 ⌘V 上字的软件）
- 麦克风只跟着语音软件开（`VoiceMic.swift` 看谁在录），不单独占用
- 没启动语音（没按 ⌥、语音软件没开麦）就再按一次触发键 = 取消，画了框也取消：
  不截图、不粘贴、不留记录
- 顶部胶囊只画状态点（绿=待命，红=语音软件在录）和声纹时间线（`Timeline.swift`），不显示听写内容（只在画不了、没录上、等待文本时写一句提示）：
  有的输入法说话时不往外写字。打出的字收在看不见的输入框里
- 不抄、不改 `/Applications/屏幕批注.app`
