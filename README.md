# Cloud III Audio Lab

<img src="Assets/AppIcon-v1.png" width="112" alt="Cloud III Audio Lab 图标">

**在 Apple Silicon Mac 上，为 HyperX Cloud III 提供原生系统音效、耳机虚拟声源和可选的官方 DTS 处理。**

A standalone native macOS audio app with open-source EQ, bass presets, virtual headphone sources, and an optional local bridge to the original DTS core.

由 [Klavier (@3356292011k-blip)](https://github.com/3356292011k-blip) 创建和维护。

## 项目介绍

Cloud III 的官方 NGENUITY 控制软件目前只支持 Windows。本项目围绕「在 Mac 上体验耳机的 DTS 空间音效」构建原生界面、系统音频采集、实时缓冲与本地处理桥接。

界面和音频路由由 SwiftUI、Core Audio 与 AVAudioEngine 实现。原生模式使用 MIT 授权的 Signalsmith DSP 滤波器及系统混响/HRTF；可选 DTS 模式调用用户自行取得的官方 NGENUITY Legacy 中未经修改的 DTS 核心，经 Wine / Rosetta 在本机运行。

项目为独立实验作品，与 HyperX、HP、DTS 无隶属关系，也不是官方发布的 Mac 版 NGENUITY。

## Mac 应用下载

在 [GitHub Releases](https://github.com/3356292011k-blip/cloud-iii-audio-lab/releases) 下载独立测试版 ZIP，解压后将 `.app` 放入“应用程序”。无需源码、Python 或 Xcode，也无需保留项目文件夹。

原生音效下载即可使用，无需 DTS、Wine 或 Rosetta。只有选择“官方 DTS 空间”时，才需要在应用内导入自行取得的 NGENUITY Legacy **2.39.0.0** 安装器，并下载约 226 MB 的 Wine。可选运行文件保存在 Application Support 中，之后无需保留安装器。

下载包不包含 DTS DLL、授权文件或 Wine。需要 Apple Silicon、macOS 14.4+，使用 Mac 的 3.5 mm 耳机口或 Cloud III USB 声卡；Rosetta 仅用于 DTS 模式。当前采用本机临时签名，**尚未经过 Apple 公证**，首次打开说明与运行条件见 [下载版说明](docs/DOWNLOAD.md)。

## 界面预览

音效在侧栏按“日常聆听 / 空间体验”分组，主页右侧以项目原创的三维耳机模型展示 Cloud III，启动和连接耳机时，从侧面缓慢旋转到展示角度，约 2.4 秒后静止。可拖动模型查看侧面和背面，双击重播进场。模型以 SceneKit 实体几何构建，包含分层耳罩、软垫曲面、皮革细纹、头梁缝线、弧形金属支架与弯曲麦克风；并非官方 CAD，也不依赖外部模型下载。超重低音播放时，耳机保持稳定，周围声波随实际低频强度扩散；暂停、静音时声波淡出，切换到其他模式或应用退到后台后停止动态刷新。音量、强度和方向控制保留在左侧，开关固定在底部，支持播放中直接切换。支持系统浅色/深色外观、减少动态效果和减少透明度设置。

![新版 SwiftUI 组件预览](docs/images/ui-light.png)

[查看深色外观](docs/images/ui-dark.png)

## 已实现

- 优先使用 Cloud III USB 声卡或 Mac 的 3.5 mm 耳机口。也可在“输出设备”面板手动选择其他 USB 或蓝牙立体声输出使用原生音效。
- 十种模式：自然原声、温暖音乐、低音增强、超重低音、人声清晰、影院声场、宽立体声、环绕定位、360° 旋转声源、官方 DTS 空间。
- 播放中直接选择新模式，后台准备后交叉淡化；切换失败保留当前音效，无需手动关开。
- 原生音色强度、输出音量和虚拟声源方向可调。
- 默认输出 100%；自然原声保持单位增益，其他模式匹配加权响度，统一在音效末端限制峰值。
- 排除应用自身的输出，防止音频反馈。
- 使用无锁队列连接系统音频、处理宿主与耳机输出。
- 正常关闭时停止处理，并在合适条件下恢复原输出设备。
- 通过本机生成的音频进行空间处理开关对比。

实时音频只经过内存与本地管道，不保存、不上传。诊断只记录处理状态和帧计数。

## 架构

```mermaid
flowchart LR
    A[其他应用的系统音频] --> B[Core Audio 私有进程 tap]
    B --> C[无锁输入队列]
    C --> D{音效模式}
    D --> N[原生开源 DSP]
    D --> W[可选 DTS 流式宿主]
    N --> E[无锁输出队列]
    W --> E
    E --> F[AVAudioEngine]
    F --> G[耳机输出]
```

## 运行条件与边界

- Apple Silicon Mac，macOS 14.4 或以上。
- Cloud III 有线版可直插 Mac 的 3.5 mm 耳机口，也可使用随附 USB 声卡（`03F0:089D`）。Mac 的模拟接口会显示为“外接耳机”。
- 当前处理格式为 **48 kHz、双声道**；暂不接收游戏原生 7.1 离散输入。
- 需要 macOS 系统音频录制权限；只有 DTS 模式需要 Rosetta。
- 处理和兼容层会增加播放延迟，尚未完成端到端延迟测量。
- 暂不提供 EQ 编辑、麦克风处理、固件更新、RGB 或完整的 NGENUITY 设备管理。
- 提供独立 ZIP 下载，未经过 Apple 公证；源码构建版本仍可使用项目内依赖。
- 环绕定位和 360° 模式将双声道合为单一虚拟声源，用耳机 HRTF 定位或旋转；无头部追踪，不是游戏原生 7.1 离散渲染。

## 从源码构建

准备 Xcode Command Line Tools、Python 3.12+ 和 Git。厂商二进制不包含在本仓库中，需要使用者自行取得相应官方软件与适用的使用授权。

1. 从 [HyperX 官方下载页](https://row.hyperx.com/zh-hans/pages/ngenuity) 取得 **NGENUITY Legacy 2.39.0.0** 安装器。当前桥接只接受已研究版本的哈希，其他版本会拒绝加载；不需要执行 Windows 安装器。
2. 下载固定版本的 Wine macOS 包并准备本地运行文件：

```sh
python3 Research/download_wine.py
python3 Research/setup_runtime.py --installer /path/to/HyperX_NGENUITY_Installer_2.39.0.0.exe
```

该脚本验证归档哈希，只在忽略上传的本地目录中提取所需文件，不修改授权检查，不安装系统音频驱动。

3. 构建并打开应用：

```sh
zsh build.sh
open NativeBuild/CloudIIIAudioLab.app
```

应用优先查找自身所在项目的 `Research` 目录，构建时记录的路径仅作备用。可用 `CLOUD_III_BUILD_DIR` 指定独立构建目录。使用当前版本构建后，保持 `NativeBuild` 与完整 `Research` 目录的相对位置即可移动整个项目；单独复制 `.app` 仍不会包含运行依赖。DTS 宿主通过项目内的相对 Wine 盘符访问运行文件，支持中文项目路径。

使用时连接耳机；如使用 USB 声卡，允许 USB 配件连接，在应用内选择音效并开启，允许 macOS 请求的系统音频权限；播放中可以直接切换预设。点击关闭会恢复原声。

## 测试

不依赖厂商二进制的音频队列和拆包回归测试：

```sh
zsh test.sh
```

已经完成的本机验证包括：

| 检查 | 结果 |
| --- | --- |
| 原版核心加载、对象创建、48 kHz 参数配置 | 通过 |
| 16,384 帧流式与同设置离线处理对照 | 完整返回，RMS 误差为 0 |
| 无锁队列并发顺序、回绕与异常数值 | 200,000 帧通过 |
| 拆包、粘包和非零 Data 索引回归 | 921,600 帧通过 |
| 有界实时播放与正常关闭 | 通过，测试窗口内队列零丢帧 |

原始诊断与反编译材料不公开，公开测试摘要见 [docs/VALIDATION.md](docs/VALIDATION.md)。这些测试不代表厂商认证或与 Windows 官方软件的完整行为一致。

本地开发脚本中，`Research/check_stream.py` 需要已生成的离线脉冲参考；`Research/check_live.py` 会打开应用并播放低音量自制测试音频，首次运行需要系统音频权限。它们不会在构建或单元测试中自动执行。

## 目录

- `Sources/`：原生应用、实时音频队列和回归测试。
- `Research/`：原始宿主代码生成、版本清单、本地依赖准备与研究辅助脚本。
- `docs/`：验证摘要和开发说明。
- `build.sh`、`test.sh`：构建与不依赖厂商文件的测试入口。

## 来源与第三方组件

本项目的应用层与音频桥接属于本仓库的实现。DTS 算法、DLL、授权文件与商标属于各自权利方；它们不作为本仓库源码发布。第三方来源见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

接口研究借助 [REA](https://github.com/morluto/rea) 与 [Ghidra](https://github.com/NationalSecurityAgency/ghidra)，本地兼容环境使用 [WineHQ macOS 构建](https://github.com/Gcenx/macOS_Wine_builds)。它们不是普通源码测试的依赖。
