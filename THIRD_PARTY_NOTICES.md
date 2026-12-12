# 第三方来源

Cloud III Audio Lab 由 Klavier (@3356292011k-blip) 创建和维护。公开仓库包含项目自行编写的原生界面、音频队列、桥接宿主生成器、辅助脚本与测试，以及明确注明来源和许可证的开源 DSP 组件。

## HyperX / HP / DTS

本地运行依赖从官方 NGENUITY Legacy 安装包中取得的、未经修改的 DTS 处理核心和匹配 Cloud III 的配置。该算法、二进制、配置、授权文件与商标属于各自权利方，本仓库不包含这些文件。

- 官方来源：https://row.hyperx.com/zh-hans/pages/ngenuity
- 已研究安装器：NGENUITY Legacy 2.39.0.0。
- 固定归档与核心哈希见 `Research/runtime_manifest.json` 和宿主生成器。

项目为独立实验实现，不受 HyperX、HP 或 DTS 背书。使用者需自行取得适用的第三方软件和使用授权。

## Wine

运行兼容层来自 WineHQ macOS 构建，归档版本与哈希固定于本地运行清单。本仓库和独立应用提供下载、校验与本地配置功能，不重新分发 Wine 二进制。用户首次准备时从上述构建源直接取得固定版本。

- https://www.winehq.org/
- https://github.com/Gcenx/macOS_Wine_builds

## 研究工具

REA 与 Ghidra 用于本地接口调查。相关工具安装、第三方源码、反编译输出与分析缓存不包含在公开仓库中。

- REA：https://github.com/morluto/rea
- Ghidra：https://github.com/NationalSecurityAgency/ghidra

## Apple 框架

原生界面和音频通道使用系统提供的 SwiftUI、Core Audio 与 AVFoundation。编译需要 Apple 的开发工具与 SDK，未将其实现复制到仓库中。

## 独立应用下载包

公开的独立应用包含原创应用与桥接宿主、MIT 开源 DSP、运行版本清单及相应许可证和本说明，不捆绑 HyperX / DTS 的 DLL、配置或授权文件，也不捆绑用户的 Wine prefix。首次准备在用户本机校验其自行取得的官方安装器，并提取未经修改的设备匹配运行文件，不执行 Windows 安装器。HyperX 的公开 EULA 未授予普通再分发权：https://hyperx.com/pages/ngenuity-eula 。

## Signalsmith DSP

原生均衡器采用 Signalsmith Audio 的 MIT 授权 DSP 库，固定来源为 https://github.com/Signalsmith-Audio/dsp ，提交 `ca390d28c41ea5108a528e2e81faa4088f2f8ac8`。仅引入未经修改的 `filters.h`、`common.h`、`perf.h`，许可证全文位于 `Sources/ThirdParty/SignalsmithDSP/LICENSE.txt`，并随应用下载包提供。预设、处理桥接与立体声扩展由本项目实现；耳机 HRTF 与影院混响使用系统 AVFAudio，不属于 DTS 算法。

## 耳机展示插图

`Assets/CloudIII-Headphones-v1.png` 为本项目使用 image_gen 生成的透明背景产品插图，提示词和用途见相邻的 `CloudIII-Headphones-v1-prompt.txt`。该图片并非 HyperX 官方产品照片。图中出现的 HyperX 商标属于其权利方。

## 三维耳机展示

当前主页模型由 `Sources/HeadphoneModelView.swift` 中的项目原创几何代码构建，使用系统 SceneKit 渲染，不包含外部下载的三维模型。结构参考 Cloud III 的产品外观，属于近似建模，并非 HyperX 官方 CAD；HyperX 商标属于其权利方。之前生成的二维展示插图保留为设计素材，不再加载到运行界面。
