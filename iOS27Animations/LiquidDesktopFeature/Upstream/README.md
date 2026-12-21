# Liquid Desktop

一个 iOS 15+ 插件，包含 Dock 27 与 Folder 27（含 App 资源库）的液态玻璃效果。支持普通无根 arm64 与 RootHide arm64e。两套原版的光学参数、渲染代码及 Metal 着色器变体分别保留；不会统一两者的模糊、折射、阴影或采样策略。

| 源码基准 | 提交 |
|---|---|
| [Dock 27 0.1.35](https://github.com/SorenNing/GlassSwitchDock-Build/tree/493715f5a3dc00e4974d2a9023ad377e7d1eb45c) | `493715f5a3dc00e4974d2a9023ad377e7d1eb45c` |
| [Folder 27 0.1.18](https://github.com/SorenNing/LiquidFolder/tree/5bd41326bdada3474e63d03176973f6a3afca2f3) | `5bd41326bdada3474e63d03176973f6a3afca2f3` |

`Upstream/` 保留原版代码；Dock 的旧设置页图稿和 Sileo 包图标不导入。旧设置源码仅存档，不参与合并版构建。合并版没有 Dock 设置页、旧开关或 Sileo 图标；Dock 采用原版默认开启的行为，不读取旧开关值，后端就绪和原生回退仍是独立条件。

`Integration/` 是新增集成层。SpringBoard 加载一个包含两套前端的动态库，backboardd 加载一个动态库，由单一注册入口把各自的滤镜分发给相应原版渲染器；两套已编译 Metal 库分别内嵌。旧独立包与合并包不能同时使用。

## 构建和校验

`python3 -B tools/build.py --check` 核对 Vendor 清单、两套派生着色器的哈希和加载目标。GitHub Actions 仅在手动派发时使用原生 Xcode 编译两版，校验最终归档内的架构、路径、签名和两套渲染库。每个架构各出一个 `.deb`。构建和静态验包不等于真机共存或视觉验证。

Theseus 的许可证、NOTICE 和上游版本记录保留在 `Upstream/*/Vendor/Theseus/`，随包分发。
