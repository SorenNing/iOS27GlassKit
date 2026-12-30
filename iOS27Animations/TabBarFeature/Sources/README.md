# 27TabBar 0.5 独立运行时集成

本目录是可编辑的运行时覆盖层，不是直接注入的 standalone 产品。0.5 全部 60 文件保存在相邻 `Upstream`，仍逐文件匹配 `source-manifest.json`；`NativeGeometry.h`、`TabPresentation.swift` 也保持原始字节。原 renderer、Metal shader、几何和交互算法不替换、不简化，没有 WeChat 定制。

## 文件

- `TabBarIntegration.h/.m`：唯一 constructor、独立 gate、共享快照读取、Darwin reload、进程筛选、迟加载冲突检测和有限可见窗口扫描调度。
- `Host.h/.m`：向 Swift 暴露 gate；移除 standalone constructor；`I27TBInstallHostHooks()` 以 `dispatch_once` 安装原 `NGInstallAll`。所有原 IMP 只记录一次，关闭时不 unswizzle，只透传。
- `Bridge.swift`：原桥接完整保留，加入 `@objc detachAll`、`@objc refreshVisible`、所有权恢复、代次校验、可取消延迟工作与完整 gate。
- `verify_runtime.py`：只读源码/契约/上游 SHA-256 检查；不是 runtime 测试。

## 设置与跨进程读取契约

UI 名称是「启用液态底栏」，放在主页液态开关独立卡之后，由主工程 Settings producer 负责；本目录不编辑 Settings。

- 独立键：`TabBarEnabled`。
- 域：`com.ning.ios2627anims`。
- Darwin：`com.ning.ios2627anims/changed`。
- 默认 OFF；完全不依赖总动画 `Enabled`。
- runtime 导入 `../../../shared/TabBarConfiguration.h`，读取顺序为 `BOOL enabled = NO; CG27TBAcquireReadAccess(); CG27TBReadSnapshot(&enabled)`。读取失败/畸形/缺失都 fail-closed，不调用 `CFPreferencesCopyAppValue` 读取 Settings 沙盒域，也没有 fallback。
- 第三任务提供共享 header 和 `TabBar_ReadConfig` libSandy profile，快照固定 `/var/mobile/Library/Accessibility/iOS27Animations-tabbar.plist`，roothide `/rootfs/...` 由共享层负责。Darwin 名直接使用共享 `CG27TBChanged`。
- producer 必须先成功 publish snapshot，再发 Darwin；reset / viewWillAppear 的同步也由 producer 实现。

## 生成器必须遵守的契约

1. 本目录保留原名 `NGSystemTabsBridge` / `SystemTabsBridge` / `Theseus*` 等。它不能与原 standalone 同名直接编入同一进程；生成器须对原 ObjC 类名、Swift 类型、原全局函数、Bundle 扩展、相关 selector 引用做一致私有 I27TB 命名空间转换。
2. **必须原样保留 `objc_lookUpClass("NGSystemTabsBridge")` 的字符串字面量**。这里检测的是独立 27TabBar 的原 ObjC 类，不是本模块生成后的类。不能把这个字符串改成带 I27TB 的类名，否则会把自己误判冲突。
3. `I27TB*` 新 gate / 生命周期函数已经私有，不得重复加前缀。共享 `CG27TB*` 接口、UIKit、系统 selector、Darwin 字符串、资源相对路径也不能改。
4. 必须保留 0.5 `tools/stage.py` 及其 hosted/stability/compositor 等完整转换，不能直接拿未经 stage 的裸 vendor renderer 代替。Bridge 使用原 stage 生成的 `ngUseHostPosition`、`ngActivateNative`、`ngPrepareReplacement` 等 API。
5. 最终只编译运行时覆盖层 Host / Bridge 和生成后的完整渲染源码，不再编译 Upstream 的 Host constructor；唯一 constructor 位于 Integration。生成目录与 Sources 同深度时共享 header 相对路径保持有效。
6. gate 由 Host.h 导入 Swift bridging header。这里新增的 `stopOwnedRendering()` 仅在 teardown 时遍历本模块子树，通过原 `TheseusView.pauseRendering()` 停止表面，不修改原 renderer 算法；`TheseusView` 引用也要一致 namespacing。

## 生命周期与安全恢复

- 只在 iOS 16+ / iPhone / 主 `.app` 进程启用。排除 SpringBoard、`.appex` / `NSExtension`、可执行文件不匹配的宿主；至少遵守主工程 `ApplicationHookScope.h` 的 `com.tencent.wetype` 及子域排除，并增加常见输入法主 App 标识。
- UIKit 初始化和每次 reload 均切回主线程。读取快照后立即更新独立 gate。
- NO→YES 不等待下一次 layout：0、0.20、0.60 秒三次有限扫描；最多 16 scenes / 128 窗口候选 / 32 可见 windows / 4096 节点 / 48 层，每节点最多 128 子项。只发现标准系统 `UITabBar`，原 0.5 的几何、原生控件/资源/可访问性等准入条件仍生效。
- YES→NO：立刻 `detachAll`，清空 state/observed，废弃生命周期世代；invalidate 内容 Timer / 展示 CADisplayLink，cancel fallback / activation 工作项，清空激活和首帧闭包，禁用并隐藏玻璃视图，暂停自有 Theseus 表面/触控/层动画，移除本模块覆盖层。
- 首次接管前保存原生 `bar.layer.mask`。仅当当前 mask 仍然是该 state 的 `nativeMask` 时恢复首次快照。当前 mask 已被其它模块换掉时绝不改写，且本轮会话让出该底栏，避免下一次刷新夺回；显式停用后才清空让出记录。
- 原生 bar 的 hidden / alpha / interaction 不被修改；只恢复本模块接管的 mask，原生 UI 因此恢复。不 unswizzle，不还原别模块的属性。
- `update` 在 preserve/交互分支前检查 gate；reveal / attach / preserve / sync / apply / activate / usesOverlay 和所有可复活回调都检查 gate 或共用 canUpdate/ownership 检查。关闭时 Host hit/layout/window/selection hook 纯原函数透传。
- renderer capture 中不还原 mask、不新挂载。嵌套 capture depth 清零后通过下一轮主队列 reload 调和，避免在 capture defer 栈展开期间改动层树。
- 已有或后加载的 standalone `NGSystemTabsBridge` 都使本模块永久 fail-closed：原子锁存 conflict、gate OFF、主线程恢复 owned；后续开关不能解除冲突。`_dyld_register_func_for_add_image` 回调不在 dyld 锁里调用 ObjC/UIKit，只合并排队检查；正常 gate 也会复核 class。

## 资源

固定新包名：`Library/Application Support/iOS27Animations/LiquidGlassResources.bundle`，要求内含 `default.metallib`。缺失则不接管 native UI。

查找顺序支持：当前集成 `iOS2627Anims.dylib` 的真实安装前缀（MobileSubstrate / TweakInject，含 roothide 随机 jbroot）、同 dylib 相对的 `LiquidGlassResources.bundle`、可用的 roothide C `jbroot` 转换、`/var/jb/...`、rootful `/Library/...`。`dladdr` 仅锚定本模块自己的静态 anchor，从不定位原 standalone，也不再查旧 `TheseusSystemTabsResources.bundle`。

## 已执行检查与限制

- `python3 iOS27Animations/TabBarFeature/Sources/verify_runtime.py`：40 项通过，含全部 60 个 Upstream SHA-256、两个纯几何/展示文件字节一致、唯一 constructor、原 IMP 幂等、gate/恢复/资源/所有新增 static 函数前置声明。
- 本机有 clang、iPhoneOS16.5 SDK，无 swiftc / swift-frontend。Host.m 已通过 arm64 iOS16 严格 `-fsyntax-only -Wall -Wextra -Werror -Wstrict-prototypes -Wmissing-prototypes`。
- 共享 TabBarConfiguration.h 尚由并行任务交付；Integration.m 用约定的三个 extern ABI 声明替代缺失 import 的 stdin 语法检查已通过 arm64，同样严格参数、没有链接。原文件保持真实 shared import，不提交假 header。真实共享 header 到位后必须重跑。
- 后续双目标重复语法检查调用超时，未把它算作通过；双架构真实生成编译由父任务统一执行。本子任务没有构建、链接、注入、安装、重启、commit、dispatch 或修改远端。
- Swift 未能 parse/typecheck；不存在已通过 Swift 编译或真机 runtime 的声明。需后续验证 Swift 6 actor/typecheck、主线程热开关、正在按压/拖拽/导航过渡时关闭、原 mask 非空/外模块接管、capture 嵌套中关闭、多 scene、后台/恢复、独立包启动前及后加载冲突、rootless/roothide 资源路径。
- 本任务只写 Sources 及此 README；未编辑 Makefile、Settings、workflow、Generated、Upstream 或任何其它模块。
