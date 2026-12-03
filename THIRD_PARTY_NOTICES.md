# 第三方来源

Cloud III Audio Lab 由 Klavier (@3356292011k-blip) 创建和维护。公开仓库包含项目自行编写的原生界面、音频队列、桥接宿主生成器、辅助脚本与测试。

## HyperX / HP / DTS

本地运行依赖从官方 NGENUITY Legacy 安装包中取得的、未经修改的 DTS 处理核心和匹配 Cloud III 的配置。该算法、二进制、配置、授权文件与商标属于各自权利方，本仓库不包含这些文件。

- 官方来源：https://row.hyperx.com/zh-hans/pages/ngenuity
- 已研究安装器：NGENUITY Legacy 2.39.0.0。
- 固定归档与核心哈希见 `Research/runtime_manifest.json` 和宿主生成器。

项目为独立实验实现，不受 HyperX、HP 或 DTS 背书。使用者需自行取得适用的第三方软件和使用授权。

## Wine

运行兼容层来自 WineHQ macOS 构建，归档版本与哈希固定于本地运行清单。本仓库仅提供下载、校验与本地配置脚本，不重新分发 Wine 二进制。

- https://www.winehq.org/
- https://github.com/Gcenx/macOS_Wine_builds

## 研究工具

REA 与 Ghidra 用于本地接口调查。相关工具安装、第三方源码、反编译输出与分析缓存不包含在公开仓库中。

- REA：https://github.com/morluto/rea
- Ghidra：https://github.com/NationalSecurityAgency/ghidra

## Apple 框架

原生界面和音频通道使用系统提供的 SwiftUI、Core Audio 与 AVFoundation。编译需要 Apple 的开发工具与 SDK，未将其实现复制到仓库中。
