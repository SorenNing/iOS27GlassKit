# История изменений

## 1.0.33 — 系统全局玻璃真正焊接到按钮本体

- 修复系统全局玻璃挂不住、圆形和胶囊玻璃会闪、时有时无：导航栏与工具栏的玻璃改为归按钮/标题/合并按钮组本体所有，首次进入时挂载一次，之后永不因扫描不到而移除或重建，扫描只负责发现新按钮。
- 玻璃几何只跟随按钮自身的 bounds，可见性完全继承按钮；删除过渡期逐帧改玻璃位置/透明度的 displayLink 和独立宿主抄坐标路径，push/pop 与交互返回由系统带着按钮和玻璃一起动。
- 仅当关闭系统全局玻璃功能时才移除玻璃；系统若清掉子视图，只在按钮自身 layout 时把同一个玻璃实例插回。
- 本次只改系统全局玻璃（导航栏/工具栏）；液态桌面、底栏、通知、手电筒、动画及 Safari/搜索玻璃未改，玻璃材质参数未改。

## 1.0.31 — 导航玻璃焊接至按钮与标题本体

- 导航按钮与标题玻璃改为控件本体子视图，使用控件本地坐标；跟随 UIKit 的位置、变换和透明度，不依赖独立导航宿主追帧。
- 私有绘制按钮无 UILabel/UIImageView 时用本体 bounds 兜底；空内容过渡帧沿用已有玻璃本地位置，避免按钮胶囊消失。
- 仅构建 RootHide 64e。

## 1.0.30 — 系统导航按钮内容识别兜底

## 1.0.29 — 系统导航 UI 与资源库搜索稳定性

- 修复顶部渐变模糊被系统导航背景清理逻辑递归清空的问题；默认开启顶部渐变模糊，仍可在设置中关闭。
- 补齐资源库搜索栏的子视图加入与重新入窗生命周期回调，保持系统搜索字段玻璃持续挂载。
- 系统导航按钮补齐独立 UIControl 扫描，短标题统一 17pt 并扩展测量宽度避免省略截断；圆钮/胶囊维持 44pt 高度。
- 本次只改系统 UI、导航栏与资源库搜索；其他功能和玻璃光学配方不变。

## 0.3.59 — 玻璃编辑菜单与设置分组

- 从 TheseusMenu 1.2 源码接入超薄玻璃编辑菜单，在主 dylib 编译；默认关闭，保留原生编辑动作。
- 液态相关功能合为一张卡片，通知横幅和通知玻璃合为一张卡片；「启用27手电筒」和「启用玻璃编辑菜单」同卡独立。
- 合并视图刷新并限制扫描范围。整包 XZ 无损压缩，保留所有签名和资源。

## 0.3.58 — Reborn Beta 2.2 动画核心

- 从源码完整替换 1.5.5 动画引擎，采用原作者 bazik1337 的 Reborn Beta 2.2（`d00bd06f`），包含底部小白条与关闭 App 图标圆角修复。不并行运行两套动画引擎。
- 保留原包名、已有开关的保存值和液态扩展的入口。动画页新增「跟随系统缩放壁纸」；删除 Reborn 不支持的开关速度、弯曲、回弹、飞入距离与全局慢动作控制。不迁移或覆盖旧偏好值。
- 只在合并层适配偏好域、进程入口及既有开销优化，液态桌面、底栏、开关、通知、键盘和手电筒源码未改。原版 Reborn 目录保留为未参与合并构建的快照。

## 0.3.57 — 液态桌面整链路降耗

- Dock 避免重复登记未绑定视图；Dock 与文件夹复用未变化的后端就绪状态（包括关闭态）。
- 文件夹和资源库关闭时不为未绑定视图创建生命周期；合并同批解锁、前台和偏好刷新，重新启用时兼顾已经显示的视图。
- 合成分发一次取出 Dock/文件夹的路由数据，渲染器不二次查表。正式包不做文件夹/资源库诊断采集、JSON 写盘和诊断完成回调。
- 27 动画主模块在偏好变化时更新角标及 App 动画的开关快照，热路径不再进入偏好缓存锁，仍遵循减少动态效果设置。
- 三套 Metal 源、GPU 编码、实时背景、光学、分辨率与帧率策略不变；真机需与独立版对照测帧时、负载和温升。

## 0.3.56 — 降低资源库滚动的合成线程争用

- `backboardd` 按卡片槽位独立同步几何状态，不再让单张卡片的通知读取占用所有卡片共享的锁。保留即时状态更新和原有退役处理。
- 资源库边缘裁切产生的临时尺寸不再反复挤掉完整卡片的常用纹理；保持 48 个缓存槽上限，仅同尺寸、同格式复用，GPU 尚在使用的纹理不回收。
- 不改变实时背景采样、着色器、分辨率、渲染通道、帧率策略或 Dock 外观。真机滚动性能和温升仍需复测。

## 0.3.55 — 减少资源库滚动时的重复合成工作

- 保留 0.3.54 的「更多 App」图标排除规则。滤镜对象地址变化但类型、样式、分组、探测模式均未改变时，直接采用现有滤镜，不开启无效的 Core Animation 事务。
- 后端复用同一帧已校验的纹理裁切结果，不再为编码重复计算。保持实时采样、渲染通道、模糊、阴影、分辨率与着色器不变。

## 0.3.54 — 阻止 App 资源库更多图标重复申请玻璃

- 根据设备日志，仅排除 App 资源库的「更多 App」图标及其子类，避免为没有玻璃的图标创建状态或排队重试；系统回调照常执行，分类卡片玻璃不受此门控影响。
- 取消 0.3.53 新增的资源库背景色和合成滤镜读回检查，恢复独立版写入路径。Dock 与后端渲染行为、原版素材、光学参数、分辨率不改。

## 0.3.53 — 液态桌面滚动降耗

- App 资源库只在图层属性实际需要变更时提交玻璃样式，保留原生目标值用于恢复。
- Dock 几何变化时只写实际变化的图层属性，未变化的圆角、裁切、轮廓不提交。
- 液态桌面使用单独的设置通知，其他动画设置不再连带刷新 Dock 和资源库。
- 原版 217 文件、Metal 着色器、光学参数、分辨率、实时背景与动画策略不变。

## 0.3.52 — 液态桌面源码合并

- 完整保留 Liquid Desktop 0.1.0 的 217 个原始文件。Dock、文件夹、App 资源库和后端均从原版源码重新编译；原版渲染器、着色器和光学参数不变。
- 在「液态开关」与「液态底栏」之间新增独立卡片「启用液态桌面」，默认关闭，不依赖其他开关。
- 同一个 27 动画安装包包含两套进程范围独立的液态桌面模块；不需要安装独立的 Liquid Desktop。

## 0.3.51 — 底栏兼容性与性能

- 新增「隐藏底栏冗余按钮」二级页，包含总开关和 10 款 App 的 12 个独立开关。总开关关闭后保留单项设置。
- 美团优先读取原生按钮列表，并限制视频、小团的隐藏匹配；淘宝补齐空白圆图标检测及首页兜底；京东优先转发一次原生点击；同程在栏位进入窗口和布局时尝试提前接管。
- 减少重复主题解析、隐藏栏位的图标提取和相同几何值的显示链唤醒。空闲元数据巡检降至 1 Hz，保留原渲染和动画帧率。

## 0.3.50 — 10 款 App 冗余栏位隐藏 + 美团/淘宝/腾讯视频/京东/TikTok/网易云专项修复

- **10 款 App 指定冗余栏位展示层隐藏（保留真实原生下标映射，点击绝不串页）**：新增 `NGSystemTabShouldHideSlot` / `NGCustomCollectSlotLabels` 与 `Bridge.swift` `TabData.nativeIndex` / `filterHiddenTabs`（同时覆盖自定义底栏与标准 `UITabBar` 路径，保底至少保留 2 栏）：
  - 拼多多隐藏「多多视频」、淘宝隐藏「视频」、京东隐藏「逛」、美团隐藏「视频」与「小团」（同步识别 `AITuan` 类名与 `tabName`）、中国电信隐藏「星播客」、汽水音乐隐藏「听抖音」、X 隐藏「Grok」、腾讯视频隐藏「短剧」与「购物」、红果短剧隐藏「商城」、同程旅行隐藏「领福利」。
- **美团（`com.meituan.imeituan`）消除启动 5 栏→4 栏闪烁跳变**：启动首帧即通过类名与标签过滤掉「视频」与「小团」，无论远程配置是否动态移除「视频」，界面均稳定呈现 3 栏（「首页」「购物车」「我的」），彻底消除宽度跳变。
- **淘宝（`com.taobao.taobao4iphone`）修复首页变成实心橙色圆球**：新增 `NGImageIsPlainSolidDisc` 检测纯色/渐变无内部图案的空白圆球，`NGTabSnapshotIconView` 不再误隐藏 PUA 字体图标 `UILabel`（保留 `omni.ttf` 白色字标），`NGSystemTabSanitizeIconImage` 同时接入自定义与标准 `UITabBar` 路径，优先合成带字标前景或回退非圆球首页图标。
- **腾讯视频（`com.tencent.live4iphone`）修复不生效**：放行 `FloatTabBar`/`FloatingTabBar` 避免被黑名单误拦截，放宽 KMM 浮动胶囊几何宽度与底边阈值、放开 6 槽位上限、扩展深层 KMM/Kuikly Flex 行容器与窗口 BFS 遍历深度（28 层 / 2560 节点）、补充 `qlTabBar`/`qnbTabBar`/`floatTabBar`/`kmmTabBar` 控制器属性与自定义 `*Tap*`/`*Click*` 手势及富文本选态识别。
- **京东（`com.360buy.jdmobile`）修复点击偶发失效**：`NGCustomClassNameBlacklisted` 放行 `JDTabBarFloatingView`；`NGCustomActivateControl` 改为优先驱动 `tabButtonTapped:` / `buttonAction:` / `JDTabBarButton` 真实 `UIControl` 事件并核验选态切换，未生效时自动补发 `setSelectedIndex:isTap:` / `setSelectedIndex:animated:` / `UITabBarController.selectedIndex`；`Bridge.swift` `activate()` 容忍宿主动态重建按钮实例不再静默丢弃点击。
- **TikTok（`com.zhiliaoapp.musically`）统一 `+` 圆钮与主胶囊材质 + 修复收件箱/主页纯白**：`NGSystemTabSearchButton`（含转场快照）对自定义宿主统一采用与主胶囊一致的深色清透玻璃（`NGDouyinPurifyClearBackdrop` + `alpha 0.04`）与浅色液态玻璃，并尊重显式 `overrideUserInterfaceStyle`；`NGCustomEffectiveStyle` 优先按 TikTok 当前分栏（收件箱/主页/商城）结合系统屏幕明暗模式判定，绕过 `TTKTabBar` 底层深色覆盖，彻底修复收件箱与主页底栏纯白看不清。
- **网易云音乐（`com.netease.cloudmusic`）去除底部模糊雾层**：`NGCustomViewIsPreservedAccessory` 排除 `NMTabBarPlayingMediaBackgroundView` / `MCBlurView`，`NGSystemTabSyncChildMasks` 同步对同级 `mediaBgView`（`NMTabBarPlayingMediaBackgroundView`）与播放器 `topMaskView` 套用非破坏性透明遮罩，保留悬浮迷你播放条与按钮点击同时彻底去除底部模糊。

## 0.3.49 — 实测 10 项专项根治（同程防崩/腾讯视频防死锁/京东淘宝电信美团TikTok/X/汽水/网易云全修）

- **同程旅行（`com.tongcheng.iphone`）彻底根治启动栈溢出闪退**：`NGCustomIsForbiddenSystemBaseClass` 禁止 hook `UIScrollView`/`UICollectionView` 等系统基类，`NGCustomHookConcreteBarClass` 拦截任意父子类共用跳板递归；`NGSystemTabFindCustomBarInWindow` 将同程内层 `UIScrollView` 提升挂载至自定义容器 `TCTSlideTab`。
- **腾讯视频（`com.tencent.live4iphone`）消除启动 20 秒看门狗死锁（`0x8BADF00D`）**：`NGInstallAll` / `NGInstallLayerHooks` / `NGInstallManagedWindowHitHook` / `NGInstallCustomVCDidAppearHook` 全部改用纯 C `objc_getClass(...)`，杜绝 dyld 构造期触发 `UIView +initialize` → `UIScreen` 跨线程死锁。
- **京东 / 中国电信（`com.360buy.jdmobile` / `CtClient`）消除冷启先闪原生底栏**：新增 `NGCustomPrehookKnownTargetClasses` 预挂接 `JDTabBar` / `JDTabBarFloatingView`、`PFBGroupTabBar`、`SSTabBar`、`AMNewTabBar`、`TFNCustomTabBar`、`TCTSlideTab`，并为中国电信 `ESTabbarButton` 挂载 `NGCustomSlotDidMoveToWindow` 首帧同步发现。
- **京东 / 淘宝（`com.360buy.jdmobile` / `com.taobao.taobao4iphone`）图标放大标准化 + 冷启补刷 + 首页去蓝圆**：新增缓存式透明留白裁剪 `NGCustomNormalizeIconImage` 使图标饱满贴合 `28pt` 图标框；`TabData.usedTextFallback` 触发周期重扫解决淘宝首帧无图需点击才出；放宽 `NGImageIsMulticolor` 品牌纯色图标判定，修复淘宝首页变实心蓝圆。
- **美团（`com.meituan.imeituan`）找回第 4 个「我的」按钮**：扩展美团槽位类匹配并在 `NGCustomTabControls` 步骤 `0b` 自动补齐同父视图同行非重叠兄弟按钮、覆盖率不足 `78%` 时不提前截断。
- **TikTok（`com.zhiliaoapp.musically`）修复收件箱/主页异常白与 `+` 号不可点击**：`NGSystemTabCreateSearchButton` 为自定义宿主补挂 `NGDouyinAttachTouchShield`；`NGActivateCustomPlusButton` 升级为完整 5 级拍摄激活链；`NGCustomBarVisualIsDark` / `NGCustomEffectiveStyle` 递归检测背景/富文本色并在收件箱与主页跟随浅色模式。
- **X（`com.atebits.Tweetie2`）修复首页房子变实心黑圆**：新增 `NGTabViewLooksLikeDotOrBadge`、`NGImageIsSolidDisc` 与 `NGCustomExtractXTabIcon` 过滤未读圆点与纯色圆块，`Bridge.swift` 优先更新有效图标防脏缓存锁死。
- **汽水音乐（`com.soda.music`）彻底消除英文标签**：因原生大字图标已自带完整中文字，`NGCustomButtonTitle` 对汽水音乐返回 `nil`，居中显示大字图标且不再叠加 `discover`/`Selected`/`mine`。
- **网易云音乐（`com.netease.cloudmusic`）修复遮挡播放器、冷启双行文字与「我的」变暂停图标**：切换为 `54pt` 轻薄胶囊并下沉 `4pt` 留出空隙绝不挡播放器；`NGTabSnapshotIconView` 改为递归隐藏全部子层级 `UILabel`（含 `UIButton.titleLabel`）；`NGSystemTabBarIconForTab` 跳过保留的 MiniPlayer 附件防止误抓暂停 `||` 图标。

## 0.3.48 — 12 款第三方 App 全面逐包核查与专项根治（网易云/TikTok/电信/京东/美团/红果/汽水/拼多多/淘宝/X/同程/腾讯视频）

- **网易云音乐（`com.netease.cloudmusic`）MiniPlayer 保留与触摸直通（`NGSystemTabUsesChildMasking` / `NGSystemTabSyncChildMasks` / `NGCustomViewIsPreservedAccessory`）**：基于 `NMTabBarController` / `NMTabBar` / `NMTabBarPlayingMediaView` 实机头文件，不再对整个 `NMTabBar` 加 `bar.layer.mask` 误藏播放器，改为仅遮罩底层 Tab 项与背景，精准放行 `PlayingMedia` / `MediaBaseFloating` / `MediaSongFloating` / `MediaAIDJFloating` / `MiniBar` 等悬浮播放栏，并在 `NGHit` / `NGCustomBarHit` / `NGDouyinWindowHit` 优先直通播放器点击、支持最高 `164pt` 容器高度。
- **TikTok（`com.zhiliaoapp.musically`）切页与误挂代理修复（`NGCustomActivateControl` / `NGSystemTabShouldIgnoreBar`）**：强制 `TTKTabBar`（含保留隐藏系统子视图的场景）走自定义引擎，屏蔽 `TTKFakeTabBar` 代理干扰；按 `TTKTabBarButton` 真实方法依次驱动 `onTouchUpInside:`、手势识别器目标与 `TTKTabBarController -updateSelectedButtonType:`（并核验切页结果防止静默吞点击），按 `selectedButtonType` / `validIndex` 精确回读选中页。
- **中国电信（`CtClient`）GIF/背景图图标恢复（`NGCustomExtractVendorIcon` / `NGTabImageFromImageView` / `NGTabImageFromButton`）**：针对 `ESTabbarButton` + `ESTabbarGifBtn`，新增 `imageBtn` / `topImageBtn`、`gifIV`、`smallImgData` / `smallSelectImgData` / `bigImgData` / `bigSelectImgData`（GIF/PNG `NSData` 解码缓存）、`currentFrame` / `animatedImage.posterImage` / `imageLazilyCachedAtIndex:` 与 `UIButton` 背景图提取。
- **京东 / 美团 / 红果短剧（`com.360buy.jdmobile` / `com.meituan.imeituan` / `com.phoenix.video`）底栏发现、选态与切页修复**：将 `NGSystemTabFindCustomBarInWindow` 升级为反向 BFS 并在遍历时剪枝首页巨型 `UIScrollView` 信息流，补充 `viewDidAppear:` 开屏后轻量化补扫；`NGCustomControllerTabBarCandidate` 优先探测自定义属性（`groupTabBarView` / `mainTabBar` / `ssTabBar` 等）再兜底 `UITabBarController.tabBar`；放宽悬浮与伴生 AI 按钮底栏几何阈值（支持 `JDTabBarFloatingView` + `JDTabBarJoyAIView`），并接入京东 `getItemBtnsCount`/`itemAtIndex:`/`setSelectedIndex:isTap:`、美团 `PFBGroupBuyTabBarView -handleClickAtItemView:`/`PFBGroupBuyTabBarItemView`、`PFBElderTabBar` 及红果 `SSTabBarButton`/`SSTabBarTextButton` `tabBarButtonTappedBlock` / `setSelectIndex:`。
- **汽水音乐（`com.soda.music`）中文标签与 SwiftUI 首页兜底（`NGTabStringHasCJK` / `NGCustomButtonTitle` / `NGSystemTabCustomIconForState`）**：当 `UITabBarItem.title` 为内部英文键而可见 `UILabel`（含 `attributedText`）或子视图 `accessibilityLabel` 含中文时优先选用中文标题，并在槽位采用 SwiftUI 绘制时回退读取 `UITabBarItem` 图标。
- **拼多多 / 淘宝 / X / 同程旅行 / 腾讯视频联动加固**：补齐 `AMNewTabBar` `items`/`selectedItem` 选态匹配与 `didSelectedTabBarItem:idx:` 切页、`XNavigation14TabBarItemView` 槽位识别、同程 `IndexTabControl`/`yyimgIcon` 强制自定义路径与 `UITabBar.delegate` `tabBar:didSelectItem:` 兜底；保留 `AliUITabBar` 原生/自定义双兼容路径。

## 0.3.47 — 液态底栏统一适配 12 款第三方 App（自定义 UIView / UITabBar 通用引擎）

- **新增 12 款 App 统一自定义底栏引擎（`NGCustomHostProfile` / `NGSystemTabFindCustomBarInWindow` / `NGCustomTabControls` / `NGSystemTabEnsureCustomBarHooks`）**：定向覆盖网易云音乐（`com.netease.cloudmusic`）、淘宝（`com.taobao.taobao4iphone`）、京东（`com.360buy.jdmobile`）、美团（`com.meituan.imeituan`）、拼多多（`com.xunmeng.pinduoduo`）、腾讯视频（`com.tencent.live4iphone`）、红果短剧（`com.phoenix.video`）、汽水音乐（`com.soda.music`）、X（`com.atebits.Tweetie2`，支持 `XNavigation.TabBarView` 与 `T1TabBarViewController` 最多 6 栏纯图标 54pt 轻薄胶囊）、TikTok（`com.zhiliaoapp.musically`，扩展英文 `Create`/`Post`/`Camera`/`Home`/`Friends` 识别与独立 `+` 圆钮）、同程旅行（`com.tongcheng.iphone`）与中国电信（`CtClient`）；严格隔离于这 12 款进程，对系统应用、微信、QQ 与抖音既有路径零改动。
- **支持纯 `UIView` 自定义底栏与四重防误判门禁**：将 `NGSystemTabsBridge`、`SystemTabsState`、图层 Mask 守护、快照/Portal 拦截与模态安全 `UIWindow -hitTest:withEvent:` 泛化至 `UIView`；通过类名白/黑名单（严格排除商品加购/结算栏、评论输入栏、迷你播放器、滑块与二级页 pushed VC）、底部几何与等宽比例校验（`maxW/minW <= 1.75`）、最深容器优先与首类锁定，仅对实际发现的具体底栏子类动态挂钩（绝不污染 `UIView.class`），并内置 0.35s–9s 自取消开屏广告引导扫描与父容器隐藏联动（二级页自动隐藏胶囊）。
- **多形态图标/选态/切页/深浅色统一还原**：支持 `UIImageView`/`UIButton`/`CALayer.contents`/Lottie/PAG/GIF 与图标字体 `UILabel`（`omni.ttf`/`RooIconFont`/`iconfont.ttf`）提取，并经 `NGImageIsMulticolor` 自动保留彩色品牌原色图标与单色模板着染；4 级选中检测（`selectedIndex` -> `isSelected`/`status==2`/`UIAccessibilityTraitSelected`/`highlighted` -> 1-of-N 颜色离群 -> 末次激活缓存）、6 级安全切页激活链（`UIControl` -> 内层控件 -> `UITapGestureRecognizer` `_targets` -> `UICollectionView` -> 宿主控制器 -> 底栏选择器）以及深色页清透玻璃自动切换。

## 0.3.46 — 抖音液态底栏升级为清透玻璃档（去系统灰雾滤镜）

- **主胶囊与独立拍摄 `+` 圆钮同步升级为清透玻璃（`NGDouyinPurifyClearBackdrop` / `NGSystemTabStyleDouyinGlass` / `NGSystemTabSearchButton`）**：在抖音深色视频流页自动剔除 `UIBlurEffectStyleSystemUltraThinMaterialDark` 底层 `CABackdropLayer` 附带的灰雾压暗滤镜（`luminanceCurveMap` / `colorMatrix` / `colorBrightness` / `vibrantDark` 等）及额外灰底着色子视图，仅保留柔和 `gaussianBlur`（半径柔和收敛至 `12.0`）与自然 `colorSaturate`（`<=1.30`）；将压底透明度从 `white:0.06 alpha:0.14` 降至 `white:0.0 alpha:0.04`，选中胶囊同步轻量化为 `white:1.0 alpha:0.12`，让背后视频色彩自然透出且保持图标文字清晰；切换至消息/我的等浅色页时自动完整还原系统浅色磨砂玻璃。

## 0.3.45 — 根治抖音主胶囊无法点击切页与无法长按拖动

- **抖音真实切页回调修复（`NGDouyinActivateControl` / `NGDouyinTabBarController` / `NGDouyinButtonValidIndex`）**：对齐抖音 40.x 原生切页路径，优先向 `UITabBarController` 转发 `tabBarButtonDidTouchUpInside:gestureRecognizer:` 并原样回传按钮的 `singleTapGes`（解决直接写 `selectedIndex` 被抖音覆盖吞掉、`UIControlEventTouchUpInside` 无效导致点击/拖动松手均不切页的问题）；`NGSystemTabSelectedIndex` 优先按 `validIndex == controller.selectedIndex` 同步回读最新选中索引，同时保留 `status == 2` 兜底；仅在同页重点击时尊重 `DYYYDisableHomeRefresh` 的 `userInteractionEnabled == NO`，不再误伤跨页切换；`NGActivateDouyinPlusButton` 保留已生效的控件触发并补充 `plusTabBarButtonDidClick:` 兜底。
- **主胶囊长按/拖动/点击手势防抢占修复（`NGDouyinGlassGestureDelegate` / `NGDouyinWrapGlassGestures`）**：移除挂在主胶囊上的冲突辅助手势与重复同页点击识别器，直接代理 `I27TBTheseusTabBar` 自有的 `pressGesture`、`panGesture` 与 `ngTap`，在保持胶囊内部三手势互斥关系的同时，对一切抖音父级视图/视频流/侧边栏外部手势显式声明 `shouldBeRequiredToFailBy = YES`、`shouldRequireFailureOf = NO`、`shouldRecognizeSimultaneously = NO`；同时 `NGSystemTabControlEnabled` 对抖音通用按钮以可见性为准，避免 `UIButton.enabled == NO` 冻结手势入口。

## 0.3.44 — 抖音液态底栏三项根治 + QQ 深浅色模式实时跟随修复

- **QQ 深浅色模式双向跟随与对比度着染修复（`NGSystemTabEffectiveStyle` / `NGQQQueryManagersDarkState` / `NGQQInspectVisualDarkState` / `NGSystemTabPreferredSelectedTint`）**：
  - 联合查询单页暗色覆盖、`QQThemeManager`（`isNightSwitchOn`/`isNightModeThemeEnabled`/`isCommonNightModeThemeEnabled`/`isConciseNightModeThemeEnabled`/`isNightThemeId:`）、`QUIThemeManager`（`themeWithThemeID:curThemeID -> isDarkTheme`）、`QQThemeDayNightProcessor`、`QQGProNightModeUtil`、`QQHippyNightModeThemeHelper`、`QQSkinTabBar` 皮肤状态与按钮标题/背景视觉亮度，明确返回 `.dark`/`.light` 并防止旧暗色缓存位锁死浅色回切（彻底解决开启深色模式底栏不变深色、切回浅色模式底栏不变浅色的问题）。
  - 挂接 `UITabBar -traitCollectionDidChange:`、`QQSkinTabBar`（`-traitCollectionDidChange:`、`-updateTitleColorWithButton:isDarkTabBar:`、`-handleBgEffectViewWhileChangeTabStyle:`、`-changeTabStyle`、`-updateBackgroundViewNeedChangeStyle:`、`-handleThemeChangeNotification`）与 `QQToolBarRootView -handleQQThemeChangedNotification:`，在 `Bridge.swift` 订阅 QQ 主题通知（含 `QQTheme.QQThemeDayNightManager`），配合修订号 `NGSystemTabQQThemeRevision()` 与 `0.05s/0.25s/0.60s` 合并补检强制刷新图标与样式；保留 `AlwaysTemplate` 图标着染并校准选中/未选中文字图标对比度。
- **深色视频流真通透玻璃（`NGSystemTabStyleDouyinGlass`）**：解决 `0.3.43` 复用 `systemChromeMaterialLight` 叠 `0.76` 黑底导致在纯黑视频流上呈死灰砖块的问题；抖音深色页自动切换为 `UIBlurEffectStyleSystemUltraThinMaterialDark`（`white:0.06 alpha:0.14`）与半透白选中胶囊（`white:1.0 alpha:0.16`），独立 `+` 圆钮同步采用同款深色通透玻璃，浅色页自动还原浅色通透材质并清除遗留渐变动画防止回跳。
- **独立拍摄 `+` 按钮探测与点击增强（`NGDouyinViewIsPlusCandidate` / `NGSystemTabDouyinPlusButton`）**：扩大 `AWENormalModeTabBar` BFS 遍历上限（`64 -> 192`）并跳过背景/皮肤/模糊层，优先匹配 `AWENormalModeTabBarGeneralPlusButton`、`AWENormalModeTabBarGeneralPlusInnerButton`、`TabBar+Plus` 类名与无障碍标签（拍摄/发布/创作/加号），不因外层容器 `userInteractionEnabled == NO` 提前丢弃，并支持外挂同级父视图探测；首次探测写入单次 `douyin-tree` 诊断日志便于真机核验。
- **点击切页与 120Hz 拖动全链路修复（`NGDouyinWindowHit` / `NGDouyinTouchShieldGesture` / `NGDouyinActivateControl`）**：在抖音进程挂载模态安全的 `UIWindow -hitTest:withEvent:`（通过 LCA 视图层级比对确保评论/分享/弹窗等高 z-order 浮层不被拦截）直通液态底栏与 `+` 圆钮；挂载 `NGDouyinTouchShieldGesture` 阻断抖音视频流父级手势抢占点击与长按拖动；扩展控件激活至 `TouchDown` / 内层子控件及 `UITabBarController.selectedIndex` 兜底。

## 0.3.43 — 液态底栏定向适配抖音（方案 A 独立拍摄圆钮 + 高度 B 54pt 轻薄胶囊）

- 新增严格隔离的抖音宿主适配分支（`NGSystemTabIsDouyinHost` / `NGSystemTabIsDouyinBar`，仅在存在 `AWENormalModeTabBar` 与 `AWENormalModeTabBarGeneralButton` 的抖音进程生效，对非抖音 App 零改动）。
- **方案 A（独立拍摄 `+` 圆钮）**：主液态胶囊仅承载可见的 `AWENormalModeTabBarGeneralButton` 切页 Tab，自动兼容 DYYY 隐藏底栏按钮与自定义改字；检测到可见的 `AWENormalModeTabBarGeneralPlusButton` 时在右侧独立渲染 54×54 圆形液态玻璃 `+` 按钮（点按直通原生拍摄动作，不改变主胶囊选中态；DYYY 隐藏 `+` 时自动移除圆钮）。
- **高度 B（54pt 轻薄高度）**：抖音专属 `54pt` 轻薄胶囊与 `10pt` 间距，底部锚点贴近原 49pt 底栏减少视频流底部遮挡。
- 新增居中纯文字模板光栅化（`NGSystemTabDouyinTextIcon`，完美接入 120Hz 透镜折射/放大与 `DUXBadge` 红点/数字角标同步）、页面深浅主题自动联动（视频流黑底自动深色玻璃、消息/我浅色页自动浅色玻璃）以及无竞态同页点击刷新（兼容 DYYY 禁用首页刷新开关）。

## 0.3.42 — 液态底栏自适应宽度支持 4 键收窄居中（微信等 4 键 App 生效）

- 优化 `TabBarFeature/Sources/Bridge.swift` 中的 `NGTabBarAdaptiveLayout.compute`：开启「底栏自适应宽度」时，无独立搜索的 **4 键底栏**（如微信、4 键 QQ 等）新增收窄居中档位（`min(maxWidth, max(308, barWidth × 0.80))`，仅 **5 键及以上** 撑满全宽），同步微调 2 键（`0.56`）/ 3 键（`0.69`）与带独立搜索 2+1（`0.50`）/ 3+1（`0.64`）比例，各档宽度平滑递进且与系统选中胶囊比例一致。
- 在 `SystemTabsState.apply` 切换宿主宽度时同步更新 `lastSyncFrame`，避免热切换自适应宽度后立刻进入转场时出现首帧宽度回弹。

## 0.3.41 — 液态底栏新增「启用独立搜索」与「底栏自适应宽度」双开关

- 在设置页「启用液态底栏」卡片内新增两个独立默认关闭的子开关：「启用独立搜索」（`TabBarStandaloneSearchEnabled`）与「底栏自适应宽度」（`TabBarAdaptiveWidthEnabled`），复用单文件原子快照 `shared/TabBarConfiguration.h` 与 Darwin 通知实时热切换，并接入底部「重置设置」联动复位。
- 新增 `NGSystemTabItemIsSearch`（优先匹配 `UITabBarSystemItemSearch`，自定义项按标题/无障碍标签/放大镜资源名识别最右侧搜索 Tab）与 `NGSystemTabSearchButton`（63×63 圆形液态玻璃按钮，复用同款毛玻璃底托、SDF 边缘暗边/高光、柔和投影、选中底盘、角标红点、弹性按压与实时转场快照），开启独立搜索且总数 ≥ 3 时将搜索项独立到右侧，切入搜索时主胶囊自动隐藏选中滑块且不影响主胶囊 120Hz 拖动透镜。
- 新增 `NGTabBarAdaptiveLayout` 自适应宽度几何引擎（支持纯胶囊 2/3/4+ 键与带独立搜索 2+1/3+1/4+1 键以及 RTL/QQ 固定宿主自适应居中排版），两子开关互相独立、关闭主开关时自动失效，且不修改 `TabBarFeature/Upstream/` 任何文件。

## 0.3.40 — 修复 QQ 二级页返回时闪现原生扁平底栏

- 在 `TabBarFeature/Sources/Host.m` 中常驻遮罩 `QQSkinTabBar.layer`（不再因 `[skin isDescendantOfView:bar]` 跳过），并在 `QQSkinTabBar` 布局/移入父视图/帧变化时同步兜底补罩，避免直接抓屏或临时移出 `UITabBar` 时暴露原底栏。
- 补齐 `QQSkinTabBar` 全部 7 个快照/私有快照钩子（新增 `snapshotView`、`_snapshotViewAfterScreenUpdates:`、`_resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:`、`resizableSnapshotFromRect:withCapInsets:`）；QQ 固定宿主模式（`NGSystemTabPreferredHostView != nil`）下底栏快照/Portal/层级绘制返回透明占位，避免盖住或重影下方已就位的液态胶囊（非 QQ 宿主如微信零行为变化）。
- 挂接 `QQNavigationController` 标准 `popViewControllerAnimated:` / `popToRootViewControllerAnimated:` / `popToViewController:animated:` 并在转场期扫描抑制转场容器内的底部原生扁平底栏/快照视图（`NGQQSuppressTransitionBars`，关闭开关 `detach` 时自动还原）。

## 0.3.39 — 完整原样同步 27TabBar 0.6.7 + 修复 deb GNU tar 打包格式

- 完整保留 `iOS27Animations/TabBarFeature/Upstream/`（`ning682/27TabBar` `0.6.7` `63182f0`，61 个文件逐字节未修改，SHA-256 清单核验），直接由上游原生 `Upstream/tools/stage.py` 生成 33 份 Swift 零二次修改，完整引入固定全宽 Metal 视口 + GPU 缓存、满血 1.0x 清晰度、QQ 原生底栏适配、微信实时毛玻璃快照及 0.6.7 QQ/微信延迟切页与引用计数防断裂迁移保护，仅保留最小开关门控与独立资源包路径定位。
- 永久修复 `tools/normalize-package-ownership.py` 使用 `GNU_FORMAT`（替代 `PAX_FORMAT`），并在双架构验包脚本中加入禁止 PAX `'x'/'g'` 扩展头断言，杜绝长路径触发 iOS `dpkg` 拒装。

## 0.3.38 — 完整集成 KeyboardShell17 0.9.14 与 27 手电筒 0.1.15

- 完整保留 `iOS27Animations/KeyboardShell17/`（`SorenNing/KeyboardShell17` 0.9.14 `fa1d329`，32 个文件逐字节未修改，SHA-256 清单核验），通过独立集成层 `KeyboardShell17Feature` 与共享配置 `shared/KeyboardShellConfiguration.h` 在键盘设置卡片新增「启用27样式键盘」开关（默认关闭），开启时原生边缘光影 `KeyboardGlass` 自动让路防双重叠加，并提供子页复用完整 `KS17RootListController` 参数。
- 完整保留 `iOS27Animations/FlashlightFeature/Upstream/`（`SorenNing/LiquidFlashlight27` 0.1.15 `9002d2d`，141 个文件逐字节未修改，SHA-256 清单核验），通过 `FlashlightFeature` 集成层、独立资源包 `LiquidFlashlight27.bundle` 与辅助注入库 `LiquidFlashlight27Media.dylib`（及 `DEBIAN/postinst` 重启 `mediaserverd`/`cameracaptured`）新增手电筒独立设置卡片与「启用27样式手电筒」开关（默认关闭）。
- 包声明新增与独立版 `com.keyboardshell17.theme`、`com.ning.liquidflashlight27` 的互斥升级关系，同步双架构（RootHide `arm64e` 与普通无根 `arm64`）构建与校验流程。

## 1.5.9+ningzh1 — withdraw global regression, QQ-only native-owned visuals

- Restore all non-QQ runtime paths to 1.5.7; keep the shared configuration fix and original Clock reuse/replay logic. Remove the 1.5.8 global hit-test/hosting/input changes.
- Only `com.tencent.mqq` uses the passive visual adapter: the native UISwitch owns touch handling, accessibility, value changes and target/actions. No synthetic value inversion or event forwarding is performed.
- QQ glass is owned by its source switch and validated against parent/cell/list/path. Reuse, hidden/disabled state and another owner invalidate pending visual callbacks.
- QQ capture uses the real row over an opaque ancestor/system background, rather than the transparent switch-only track. Shader, renderer, material and motion constants remain unchanged.
- Fixed SHA256 baseline assertions and extracted production Foundation/QuartzCore/Swift stand-ins are included. Real QQ rendering and touch behavior still require device validation; no claim of an observed device fix.

## 1.5.8+ningzh1 — WITHDRAWN after user-confirmed visual regression

The global source-hosted scheme below failed real-device feedback and is not retained by 1.5.9.

- Non-Clock replacements now live inside their native UISwitch instead of a sibling used by host layout. Native alpha is retained; native drawing layers are masked and conditionally restored on detach.
- Pressed glass samples its own track and stays inside that switch. Gestures bind to source/parent/cell/list/path and cannot commit or restart release after reuse, host rejection, hiding or detachment.
- Added a UISwitch-only hit-test adapter with exact CGPoint ABI validation. Clock reuse/replay and application/notification animations retain their existing paths.
- Regression checks execute extracted production binding/mask/geometry and Swift finishPress/identity code on macOS stand-ins. Visible behavior still requires real-device testing.

## 1.5.7+ningzh1 — integrated liquid switch configuration fix

- Settings and SpringBoard publish the existing saved `LiquidSwitchEnabled` value to one shared snapshot; sandboxed apps no longer query a foreign preference domain.
- Read access is limited to the switch snapshot through a packaged libSandy profile. Missing or malformed updates preserve the last valid state; startup/foreground recovery and metadata diagnostics are included.
- Clock hooks, reuse handling, switch geometry, rendering and animation sources are retained. Tests cover the production snapshot/apply code and independent producer/consumer processes on macOS; real-device rendering still requires installation testing.

## 1.5.5 / Reborn 1.0.0 Beta 2

- fixed crash on ios 15
- fixed notification center cleanup on ios 15
- tested on iphone 13 pro max ios 15.0.2

## 1.5.4

- Иконка при закрытии садится точно на место иконки SnowBoard и больше не дёргается, когда её подменяет иконка рабочего стола.
- Летящая иконка больше не мыльная: при масштабе SnowBoard она рисуется в своём настоящем размере.
- При открытии иконка гнётся вместе с окном и не обрезается квадратом.
- Отскок при свайпе домой задаётся каждому закрытию напрямую и не зависит от состояния настроек SpringBoard.

## 1.5.3

- Крупные иконки (масштаб SnowBoard, темы) больше не обрезаются квадратом при закрытии и гнутся вместе с окном.
- Отскок при свайпе домой больше не пропадает до респринга.
- Новые настройки на английском и русском: на главной включение, скорость, шторка; остальное в «Дополнительно».
- После установки твик выключен, включается в Настройках.

## 1.5.2 — 2026-11-07

- При изменённом масштабе иконок SnowBoard сетка джина не накладывается на слой с иконкой.

## 1.5.1 — 2026-11-07

- Настройки: скорость открытия и закрытия, сила джина и разлёта иконок, «капля», отскок при свайпе,
  прозрачная шторка, размытие при разлёте, замедление твика и всех анимаций, сброс, респринг.
- Исправлены быстрые повторные переходы, запуск джина и восстановление иконок после анимации шторки.

## 1.5.0 — 2026-10-28

- Страница в Настройках «iOS 27 Animations» (нужен PreferenceLoader).
- Отдельные переключатели: «Открытие и закрытие» (`AppAnimations`), «Эффект джина» (`Genie`),
  «Анимация шторки» (`IconFlyIn`). Общий выключатель `Enabled` остался.
- Настройки применяются без респринга (уведомление `com.ning.ios2627anims/changed`).

## 1.4.7 — 2026-10-10

- Пакет переименован в «iOS 27 Animations».

## 1.4.6 Beta 1 — 2026-10-07

- Минимальная версия iOS снижена с 16.0 до 15.0.
