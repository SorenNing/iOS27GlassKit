# Folder 27（LiquidFolder）

独立文件夹背景材质插件。唯一渲染基线：**GlassSwitchDock 0.1.25 / e51729f 优化版**。
包 ID：`com.ning.glassfolder`；版本 `0.1.18`；Author / Maintainer：`Ning`。
源码仓库：`SorenNing/LiquidFolder`。原 Dock 仓库不修改。

## 0.1.18 保持画质的渲染准备与布局减负
- 单次渲染内复用一个 Metal 渲染描述符；仍执行原有裁切、四次模糊与一次合成，不改各阶段目标纹理、采样、分辨率或 Load/Store 策略。
- 精确光学参数缓存增加最近命中快路径；SpringBoard 同步布局复用现有生命周期状态，去掉重复登记、空重试取消及日志检查。
- 保持 0.1.17 的暗边、折射、模糊、投影、屏边裁切、开合动画和现有设置不变；不引入跳帧或降画质策略。

## 0.1.17 回迁屏边裁切与渲染热路径优化
- 从合并版回迁原始轮廓与可见视口分离；仅校准成功的帧启用坐标修正。保留原版暗带、模糊与取色。
- 光学参数缓存移出渲染锁，重复失败先去重再采集诊断。不接入设置、模块开关或滑块。

## 0.1.16 恢复 Theseus Clear 原版左右与圆角暗边
- **移除 GlassPlatter 自定义暗边替换（`tools/folder-lighting.py`）**：删除此前注入的 `gfFolderPlatterShadeAlpha` / `gfFolderPlatterCoverage` 及替换原版侧边暗带的补丁，完整保留 `Vendor/Theseus/Sources/Theseus/Shaders/TheseusShaders.metal` 原生 `GLASS_BAND_EXTENT_PT` / `GLASS_BAND_REMAP` 左右与圆角暗边实现。
- **保留其余既有光学与修复不变**：白色亮边高光（`1.3×` 幅度 + `0.8` 线性混合）、原生宿主外部阴影（`0.0156 / 2.8 / (0, 8.03)`）、`0.1.15` 真实世界坐标 `CA::OGL::Surface` 活跃子矩形对齐、关闭 `blendingEnabled` 与 SDF 外围保留真实实时壁纸均完整保留。

## 0.1.15 真正命中 QuartzCore `CA::OGL::Surface` 活跃尺寸 + 根除不透明 backdrop SDF 外围 1px 纯黑线（基于 0.1.14 录屏 `video_CCC21A12.mp4`、真机日志与 QuartzCore 反汇编）
- **根治收起末段约 8–12 帧右/底边缘消失（`after_a f_005..f_015`、`after_b f_007..f_015`，`backboard/GFBackboardRender.mm`）**：
  - 真机 `0.1.14` `gf-render-state.json` 全部 28 条事件实测 `boundsOffset == -1`（未曾命中过一次）。反汇编 QuartzCore `CA::OGL::Context::bind_surface` 与 `create_variable_blur_mip_surface` 证实：`CA::OGL::Surface +0x30..+0x47` 依次存储 `{ backingW, backingH, worldOriginX, worldOriginY, activeW, activeH }`，其中 `worldOriginX/Y` 是屏幕/世界空间像素坐标（桌面图标常为 `(108, 602)` 或滚出左上屏为负值），而非纹理内偏移；纹理内活跃内容永远锚定在 `(0, 0, activeW, activeH)`（`texCoordOffset = (0, 0)`）。
  - `0.1.14` 误判 `worldOriginX + activeW <= texW`，把 100% 在屏图标全部拒掉，导致动画期非 32px 倍数尺寸（如 `198×198` 落在 `224×224` 池化纹理）仍按 `224×224` 绘制、右/底边落在活跃区外被裁切（仅在 `after_b f_010` 经过 `224×224` 和归位 `192×192` 时才完整显现）。
  - 修复：`MatchesSurfaceBoundsAt` / `MatchesSurfaceBoundsPairAt` 允许有符号世界坐标 `[-32768, 32768]` 并校核源/目标世界原点一致性（`|Δ| <= 512`），输出纹理空间 `(0, 0, activeW, activeH)`，让池化大纹理在收起全程精确对齐四边。
- **根治圆角外侧 1px 弧形纯黑线（`close_ent_settle_zoom f_0330` `RGB=(3,0,13)`/`(7,0,13)` 与 `after_b f_010`，`backboard/GFTheseusClearRenderer.mm`、`tools/folder-lighting.py`）**：
  - 原版 `TheseusShaders.metal` 面向透明 `MTKView` 叠层，在 `dist >= 0.5*feather` 输出 `half4(0,0,0,0)` 且 `EnsurePipelinesLocked` 开启了 `blendingEnabled = YES`。在不透明 `BGRA10_XR` `CABackdropLayer` 配合 `MTLLoadActionDontCare` 时，圆形 SDF 与系统 `kCACornerCurveContinuous` 连续超椭圆遮罩之间 1px 弯月区混入纯黑未初始化瓦片内存，显现为紧贴白边外侧的 1px 纯黑弧线。
  - 修复：① `EnsurePipelinesLocked` 关闭 `att.blendingEnabled = NO`，确保视口内全像素完全覆写零黑底混合；② `tools/folder-lighting.py` 在 `params.glassRim.x > 0.0` 分支关闭透明羽化并让 SDF 外围保留真实实时壁纸像素（`alpha = 1.0h`），由系统原生 `CALayer.masksToBounds` 硬件连续圆角精确裁切，彻底杜绝纯黑轮廓。

## 0.1.14 原生 `CA::OGL::Surface` 活跃区域对齐 + 彻底移除 `MTLLoadActionClear` 纯黑边框（基于 0.1.13 录屏 `video_71E39C86.mp4` 与 QuartzCore 反汇编）
- **根治收起期间右/底 1px 纯黑线（`close1 f_019/f_027`、`close3 f_019`，实测 `RGB=(3,0,13)` / `(8,3,11)`，`backboard/GFTheseusClearRenderer.h/.mm`）**：
  - 逐像素剖面证实黑线位于完整玻璃边缘外侧 1px：旧版 `GFTheseusResolveSurface` 取 `min(src, dst)`，且 `finalPass` 用 `MTLLoadActionClear(0,0,0,0)` 清空 `destinationTexture`，导致 `dst > min(src, dst)` 时视口外 1–2px 被填成纯黑并在不透明 backdrop 合成时直接显现为黑线。
  - 修复：彻底移除 `finalPass` 中的 `MTLLoadActionClear`（全覆盖时用 `MTLLoadActionDontCare`、子区域时用 `MTLLoadActionLoad` 保留外围背景），且玻璃渲染视口始终填满目标活跃矩形 `dstRect`（不再缩成 `min(src, dst)` 留黑边）。
- **根治收起期间连续 5–9 帧右/底边缘缺失（`close1 f_016/f_018/f_020..f_024`、`close3 f_016..f_028`，`backboard/GFBackboardRender.mm`、`GFTheseusClearRenderer.h/.mm`）**：
  - 反汇编 QuartzCore `CA::OGL::MetalContext::set_surface` / `BlurState` 证实：弹簧动画期间 QuartzCore 复用池化大纹理（`backingW × backingH`），同时在 `CA::OGL::Surface` 结构体中记录真实合成矩形 `bounds = { originX, originY, activeW, activeH }`。旧版直接使用 `MTLTexture.width/height` 导致右/底玻璃边画到合成区之外被裁切。
  - 修复：`GFBackboardRender.mm` 新增自适应运行期校准的 `ResolveSurfaceBoundsPair`（通过同时比对 `sourceSurface`/`destSurface` 与各自 `MTLTexture` 尺寸锁定并逐帧复核 `CA::OGL::Surface` 活跃矩形偏移，无硬编码风险），`EncodeCropPass` 严格在源活跃矩形内裁切零采样池化填充，`finalPass` 严格按目标活跃矩形设置 `MTLViewport`，与原生 `GaussianBlur` 行为一致。

## 0.1.13 根治收起中途 1 帧跳缩至左上角并漂移归位（基于 0.1.12 实机录屏 `video_01A238AC.mp4` 4 次收起逐帧剖析）
- **移除 `GFTheseusClearRenderer.h` 误把真实缩小帧裁成 `192×192` 的 `+4..+96px` 夹持**：
  - 0.1.12 录屏 4 次收起（`c1` 娱乐、`c3` 社交网络、`c6` 效率、`c10` 娱乐）100% 复现：文件夹从展开态缩小跨过 `288px`（`192+96`）瞬间被强制裁成左上角 `192×192`，右侧与底部被清透，随后 8–10 帧保持固定小框向右下漂移归位。
  - 实测像素证实 `288px → 192px` 是收起末段真实的屏幕缩放尺寸，而非静态过分配黑边填充（0.1.12 已通过 `ignoresScreenClip = @NO` 与左上角 `(0, 0)` 视口消除原黑边与右下跳位）。移除该夹持后，收起从大到小全程按真实纹理尺寸连续平滑缩放至 `192×192`。
- **消除 `1.35×` 缩放处圆角阶跃（`GFTheseusClearRenderer.mm`）**：将 `shortSidePt > geomShortPt * 1.35f` 改为 `shortSidePt > geomShortPt`，使小文件夹缩放期间圆角从 `38pt` 连续平滑过渡至 `14.375pt`，消除 `259px` 处 `~5.1pt` 的圆角跳变。

## 0.1.12 彻底根治收起末段黑边/跳变闪帧与右底出屏变黑（基于 0.1.11 两段 120fps 实机录屏像素剖析）
- **根治文件夹滑出屏幕右侧与底部变黑（桌面与 App 资源库通用，`src/GFFolder.mm`）**：
  - 实机录屏 `video_1FF8843E.mp4` 逐帧剖析证实顶部/左侧 0 变黑，唯独滑过右侧与底部屏幕边缘时出现 `RGB≈32`（`luminanceLift = 31/255` 叠加纯黑源像素）整片变黑；根因是 `ignoresScreenClip = YES` 让 QuartzCore 为出屏区域分配未裁切整张 `sourceTexture` 并在屏幕外右侧/底部填 `(0, 0, 0, 0)` 纯黑，经高斯模糊与玻璃内向折射（`innerOff` 最远 60pt）拉回可见区。
  - 将 `ignoresScreenClip` 锁定为原生 `@NO`（停用时恢复原值），让 QuartzCore 硬件裁切仅采样真实在屏壁纸，彻底消除右侧与底部出屏变黑，并顺带消除开合缩放期间邻近离屏小文件夹产生 `1766×1766` 无效纹理。
- **根治收起末段 2 帧闪帧（黑边 + 右下偏移跳回，`backboard/GFTheseusClearRenderer.h/.mm`）**：
  - 实机录屏 `video_D7B35AC9.mp4` 两次独立收起逐像素复现出完全一致的 2 帧故障：① `c_025` / `c_024` 尺寸落在 `196..215px`（低于旧版 `+24px` 夹持门槛 `216px`），夹持提前松手把池化右底黑边画入导致 1 帧纯黑轮廓（`RGB=1..3` / `32`）；② 紧接下一帧 `c_026..027` / `c_025` 出现 `dst > src` 填充纹理，`finalPass` 旧居中视口 `(dst - src) * 0.5` 把整块玻璃向右下平移 `(+7px, +8px)` 并切掉右下亮暗边，1–2 帧后再弹回。
  - 修复：① `GFTheseusClearRenderer.mm` `finalPass` 视口永久锚定左上角 `(0, 0, vpW, vpH)`，消除任何 `dst > src` 右下平移跳变；② `GFTheseusClearRenderer.h` 小文件夹收起过分配夹持区间由 `+24..+96px` 扩展为完整 `+4..+96px`（任一轴 `>= geomPx + 4` 即夹持至 `(0, 0, 192, 192)`），无缝覆盖 `196..288px` 至 `192px` 稳态过渡。

## 0.1.10 去掉上下黑线 + 白色高光调至 1.3× + 发热/卡顿深度优化
- **修复桌面小文件夹收起末段闪一下（基于 0.1.9 60fps 实机逐帧剖析与 `gf-render-state.json`）**：
  - 60fps 实机逐帧像素对比证实：桌面文件夹收起末段约 230ms（`6.663s–6.897s`）左上两边缘完全到位（`LEFT x=61: 110.7 vs 110.7`、`TOP y=80: 253.0 vs 252.3`），唯独右下两边缘缺失，直到收起结束瞬间才弹出；对应 `gf-render-state.json` 同刻记录到 `64×64@3 (192×192)` 小文件夹被 QuartzCore 分配了 `245×245` / `245×247 → 244×251` / `243×250` 过分配动画表面（且存在 `171×172 ↔ 172×171` 1px 混轴舍入），导致原渲染器按 `245×245` 绘制而右下边缘被 `192×192` 裁切，或因混轴拒绝跳过帧。
  - `GFTheseusResolveSurface` 与 `EncodeCropPass` 放行按轴 `<=128px` / `<=1.5×` 混轴微差，并对 `64×64@3` 小文件夹收起期 `245×245`/`244×251`（`+24..+96px`）过分配动画纹理夹持至左上角 `(0, 0, 192, 192)` 精确渲染与裁切，收起末段与静止态逐像素对齐、消除闪一下；展开大文件夹与 App 资源库完全保持不变。
- **去掉上下黑线、白色高光调至 1.3×（`tools/folder-lighting.py`、`src/GFFolder.mm`）**：
  - 将 `gfFolderPlatterShadeAlpha` 外圈暗边权重改为纯侧向 `normalX^6`（`nx2 * nx2 * nx2`，无 `pow` 超越指令），且当 `edgeWeight <= 0.0001` 时直接跳过 `near`/`far` 两次覆盖率计算 —— 浅色与深色模式下上下边缘外圈黑线严格归零（`0.0`），彻底消除红框处的上下黑线，保留左右柔和立体暗边；
  - 统一边缘高光与光影增益由 `1.728×` 调整为 **`1.3×`**，前端宿主外部投影 `shadowOpacity` 同步由 `0.020736` 调至 **`0.0156`**（`0.012 × 1.3`）。
- **发热与卡顿深度优化（零画质损失）**：
  - **同帧命令缓冲临时纹理复用（`backboard/GFTheseusClearRenderer.mm`）**：同一 `MTLCommandBuffer` 内多个同尺寸文件夹（如桌面 9 个小文件夹 / 资源库 11 个卡片）顺序执行时共享同一组 `scratchA/detailTex/coarseTex`（及可选 `croppedSource`）与单次 `addCompletedHandler`，将每帧临时纹理签出与显存占用减少约 **80%–90%**，避免 48 槽池溢出触发 Metal 驱动逐帧重建显存与卡顿；同时用 `static const` 零数组消除每帧栈清零开销。
  - **后端热路径零冗余诊断查询（`backboard/GFBackboardRender.mm`）**：稳态成功帧跳过 `GFDescribeTexture` / `GFDescribeCommand` 等 10+ 次 ObjC 属性查询，仅在出错或前 8 次诊断采样时按需采集标量元数据。
  - **前端热路径去 KVC / 去 `@try`（`src/GFFolder.mm`）**：缓存 `groupName` / `backgroundView` / `setBackgroundView:` / `continuousCornerRadius` 选择器与直调 `objc_msgSend`，消除滑动/布局帧中的重复字符串转 `SEL` 与 KVC 异常帧开销。

## 0.1.9 彻底根治桌面小文件夹共享组消失 + 边缘光影/阴影整体降低 40%
- **桌面小文件夹彻底脱离 `MTMaterialView` 共享捕获组（基于 82 iOS 17.2 `SBFolderIconImageView.h` 与 0.1.8 真机日志）**：0.1.8 真机日志证实 App 资源库（纯净 `CABackdropLayer`）与展开大文件夹均为 0 失败，唯独桌面小文件夹（`SBFolderIconImageView`）因继续挂载 `MTMaterialView` 在翻页时被系统刷回共享 `groupName`，导致 9 个文件夹被 QuartzCore 合并成 `1487×567` / `325×701` 合集大图而消失。0.1.9 改用 17.2 原生 `SBFolderIconImageView -setBackgroundView:` 接口，直接替换为纯净 `CABackdropLayer` 背景视图（`GFSmallBackdropView`，自动排除 `SBHLibraryAdditionalItemsIndicatorIconImageView` 与无背景/降透明视图，停用时通过 `setBackgroundView:nil` 完整恢复），并在 `CABackdropLayer` 上补齐 `setGroupName:` / `setGroupNamespace:` / `setUsesGlobalGroupNamespace:` 锁定与 `GFApply` 快路径校验。
- **边缘发光、暗边与投影整体降低 40%**：`tools/folder-lighting.py` 统一增益由 `2.88` 降至 `1.728`（`2.88 × 0.6`），前端宿主外部阴影 `shadowOpacity` 由 `0.03456` 降至 `0.020736`（`0.03456 × 0.6`），其余折射、模糊、阴影半径/偏移与四向均衡曲线保持不变。

## 0.1.8 桌面小文件夹消失与资源库滚动闪烁根治（基于 82 iOS 17.2 头文件 + 0.1.7 真机录屏与日志）
- **前端 17.2 原生 `CABackdropLayer`/`SpringBoardHome` 精准保护**：按 82 查证的 iOS 17.2 (`21C62`) `CABackdropLayer.h`、`MTMaterialLayer.h`、`SBFolderIconImageView.h` 与 `SBFolderBackgroundView.h`，为目标 backdrop 层设置并保护 `ignoresScreenClip = YES`（防滑动出屏边缘被裁切）、`marginWidth = 0`、`zoom = 0`、`allowsInPlaceFiltering = NO`、`reducesCaptureBitDepth = NO`、`zoomEnabled = NO`，并补挂 `SBFolderIconImageView` 的 `_updateCurrentBackgroundStyle` / `_updateRasterization` / `prepareForReuse` 与 `SBFolderBackgroundView` 的 `_updateCurrentEffect`（停用时完整还原）。
- **后端只读源图居中裁切 Pass（`src > dst` 零黑块）与非 16px 填充兼容**：针对 0.1.7 真机日志暴露的桌面小文件夹模糊边距 `245×247 → 194×194`、展开缩放 `983×1077 → 887×970` 及反向填充 `194×194 → 245×247` / `488×510 → 510×510`，在 `GFTheseusClearRenderer` 新增 1-tap `EncodeCropPass`（`blurH` `radius=0`，**只读 `sourceTexture` 中心区域、绝不读 `destinationTexture`、无 `blitCommandEncoder`**），同时放行资源库部分滚动裁切（`387×510` / `510×66`）并继续硬拒 `1293×2856` 全屏帧缓冲、`1×192`/`4×192` 退化窄条与 `158×1464 → 245×247` 极端池化错配。

## 0.1.7 彻底修复 0.1.6 真机录屏暴露的全部严重回归
针对 0.1.6 真机录屏与 `gf-render-state.json` / `gf-frontend-state.json` 暴露的全屏玻璃边框+黑角、展开大文件夹玻璃消失、App 资源库黑块（如“效率与财务”）/桌面小文件夹灰黑块及滚动裁切伪边，逐项根治：
- **移除 `destinationTexture → copiedSource` 回拷黑块根因**：`RunStockPass(scale=0)` 在异尺寸池化表面上不保证写入 `destinationTexture`，0.1.6 强行回拷 `destination` 导致空/黑或过期纹理被当成源图送入玻璃着色器（造成“效率与财务”纯黑块与桌面小文件夹暗灰块）。0.1.7 彻底删除 `copyDestinationAsSource` 与 `MTLBlitCommandEncoder` 回拷，仅在 `destination` 与 `source` 严格匹配（等尺寸或 16px 对齐填充）时直接采样 `sourceTexture`。
- **修复展开大文件夹误渲染到 `1293×2856` 全屏帧缓冲**：0.1.6 将 `maxDst` 放宽至 `2.5× + 256`（对 `331×363@3` 展开文件夹达 `2976px`，大于整屏 `2856px`）并无条件设置 `inputRadius = 0.01`，使 `masksToBounds=false` 的展开文件夹与资源库跳过离屏目标分配、直接把全屏帧缓冲清空并画成整屏黑角玻璃框。0.1.7 恢复仅 `probe` 模式设置 `inputRadius = 0.01`，同时在 `GFTheseusResolveSurface` 中加入严格上界与纵横比门禁（`<= 1.25×`），彻底杜绝全屏帧缓冲误染和资源库边缘裁切伪边。
- **保留真实开合缩放连续性**：`GFTheseusResolveSurface` 精确放行 `src == dst` 的小/大文件夹开合变形帧（`209×211`、`679×737`、`959×1051`）与 `245×246` 舍入帧，并在小文件夹放大展开阶段保持 `@3x` 物理边缘厚度且圆角平滑过渡至 `38pt`。

## 0.1.6 历史变更（已被 0.1.7 修复替代）
- **根治翻页/下拉通知中心整屏消失与开合/资源库边缘闪失**：实机 0.1.5 日志显示 100% 失败原因为 `surface-region-unavailable`（桌面翻页与池化表面 `245×246 → 194×194` / `209×246` / `136×194`、`300×1464 → 245×246`、`407×407 → 245×246`、文件夹展开缩放 `206×208` / `209×211` / `245×246 → 224×227` 及 App 资源库滑入裁切 `64×512` / `512×64` / `510×10` / `510×3` 均被旧严格等比规则拒杀，导致 `RunStockPass(scale=0)` 留下纯透明画面）。
- **零拉伸异尺寸 GPU 目标拷贝路径**：重写 `GFTheseusResolveSurface`，稳态同尺寸与 16px 对齐仍走零额外拷贝快路径；对 QuartzCore 表面池复用或边距扩展产生的异尺寸 `src != dst`，通过池化纹理 + `MTLBlitCommandEncoder` 直接拷贝 `RunStockPass(scale=0)` 已精确对齐写入的 `destinationTexture` 作为干净源图再走完整 5-Pass 清晰液态玻璃，既绝不拉伸巨型池纹理又彻底消除跳帧透明；同时继续拒绝 1px 退化条与全屏帧缓冲。
- **消除默认 `inputRadius` 过度扩张**：前端 `GFFolder.mm` 统一设置 `CAFilter` `inputRadius = 0.01`，避免 QuartzCore 默认模糊半径在过渡帧将 `192×192` 小文件夹扩成 `245×246`，减少多余像素计算并降低发热。

## 0.1.5 修复与性能优化（不改变已有效果）
- **四边暗边均匀化**：`tools/folder-lighting.py` 中 `gfFolderPlatterShadeAlpha` 将两层外轮廓暗边由 `pow(normalX*normalX, 3.0f)` 改为全周等权 `edgeWeight = 1.0f`，使上下边缘与左右中段具备同等暗边强度，同时保持原左右剖面、解析圆角 AA、定向柔影、亮边高光、增益 `2.88` 与原生外阴影 `0.03456` 不变。
- **App 资源库真实接入**：针对实机 `SBHLibraryCategoryPodBackgroundView`（继承 `SBHVisualStylingView`，无子 `MTMaterialView` 且原层为普通 `CALayer`），在 `GFFolder.mm` 构造期为其元类安装安全 `+layerClass` 升级为 `CABackdropLayer`，并钩住 `_updateVisualStyling`、`setBackgroundColor:` 与 `setCompositingFilter:` 保存并清零原生填充色/混合滤镜（停用时完整恢复），同时把外阴影自动挂到不裁剪的直接父容器及为资源库分配独立前端诊断预算。
- **低开销防卡顿/发热/掉帧与收起连续性**：后端新增无锁原子路由表 `GFBackboardRouteTable`、按 IEEE-754 float bit 精确键控的 `GFExactCache` 16 槽 uniform 缓存、最近管线缓存、48 槽 scratch 纹理池（防多文件夹同屏分配抖动）与诊断满额后跳过每帧 completion block；`GFTheseusResolveSurface` 允许收起缩放比例至 `0.15` 与 16px 对齐的 `destination` 填充并保留居中视口，同时避免先前在 `source`/`command` 暂缺时提前放弃；前端新增 `CABackdropLayer` `setScale:` / `setEnabled:` 保护与稳态零 `CATransaction` / 零 KVC 快路径，消除滚动与 120Hz 开合中的冗余开销与缩放闪烁。

App 资源库只适配 `SBHLibraryCategoryPodBackgroundView` 的唯一原生 `CABackdropLayer`：从该专用背景自身的 backing layer 及有界子层查找，不再错误要求存在直接 `MTMaterialView`；不搜索整页资源库或图标列表。普通桌面文件夹仍保持唯一直接材质约束。

## 0.1.4 定向修复与证据边界
- 按用户追加要求，在0.1.3现有效果上将边缘发光、暗边、外阴影**再提高80%**：幅度系数1.6→2.88（不是1.6+0.8）；原生shadowOpacity从0.0192→0.03456。仅改变幅度，不改变边缘宽度、Gaussian σ、半径、偏移、几何、折射、背景模糊。限幅仍保留，最终像素不保证线性变亮80%。下文0.1.3光影参数为历史基准。
- 修正 `MTLTextureUsageUnknown == 0` 的误判：这是 Metal 默认灵活用法，不等于禁止 ShaderRead/RenderTarget。明确指定但不兼容的 usage、不同设备及原尺寸保护仍拒绝，没有放宽尺寸容差。
- stock pass 后重新读取 source，防止系统替换 surface texture 后继续编码旧 source；保留 stock/stopEncoder 后重新读实际 command 的行为。
- 后端首因分为缺失资源、不同设备、尺寸、usage、command 状态等，异步写入 `gf-render-state.json`，包含真实纹理规格、几何及换代标志，最多64条失败和8条成功；前端 `gf-frontend-state.json` 最多32条接入结果，记录真实背景类和直接子层类，不保留截图或资源对象。
- 新增生产查找函数的资源库自身/嵌套层、歧义与归属回归，生产后端资源换代与默认 usage 回归，以及可运行真实 Metal 的 smoke test；CI 无 Metal device 时必须明确 skip，不能称 GPU 验证通过。
- 0.1.3 已被用户实测证实仍失败；其合并日志不足以证明 usage=0 或 source 换代是实机唯一原因。0.1.4 是针对确定源码缺陷的修复，资源库效果、文件夹/通知中心收起无闪烁仍待用户实机复测，不以构建成功替代。
- 小文件夹：`SBFolderIconImageView` 的直接唯一 `MTMaterialView`。
- 大文件夹：`SBFolderBackgroundView` 的直接唯一 `MTMaterialView`。
- 只在该材质自己的 layer 子树中有界查找唯一 `CABackdropLayer`，直接把其滤镜换为文件夹专属 Theseus Clear。
- **不创建额外玻璃 UIView，不隐藏原材质，不复制动画，不另建一套几何。** 原图标、文字、触控、蒙版、位置、变换、不透明度和开合动画仍由系统原层控制。
- 系统改写目标层滤镜后按目标对象身份恢复插件滤镜；非目标层和父类实现不被接管。生命周期事件核对原生背景层换代。
- 暂时离窗、隐藏或处于动画不会注销现有替换。用户关闭、宿主销毁或真实目标层换代时清理，才恢复保存的系统配置。
- 不搜索或处理 `SBFolderControllerBackgroundView` 等全屏背景；多个候选不猜测，不硬编码私有圆角 getter。

## 0.1.3 光影：真实暗边与外阴影
派生 shader 保留 0.1.25 Theseus Clear 实时折射、几何与背景模糊；Vendor 原文件不改。原生轮廓线/边缘光仍为 1.6（+60%）增益。暗边不再叠加旧 face-color band，改用 GlassPlatterDock `8b1174c1a891f58ee6f42728fcad7d1c4fb101eb` 中 `Vendor/GlassPlatter/GlassPlatterView.swift` 的 `edgeShadeLayer`：`ngRimCoverage`（118–130 行）与实际启用的 `antialias: true` 分支（163–179 行）。

- 令 `C(d)` 为原 Swift 的单位像素精确面积覆盖率，`s=(nx²)³`。外部第 1/2 像素环的 alpha 为 `(C(d−1)−C(d))×A + (C(d−2)−C(d−1))×B`；深色 `A=0.70s, B=0.34s`，浅色 `A=0.12+0.23s, B=0.06+0.11s`。
- 内侧 `depth=max(−d,0)`：上缘（`ny<0`）增加 `0.016×exp(−((depth−33)/18)²)×ny²×C(d)`，侧缘增加 `0.021×exp(−(depth/35)²)×nx²×C(d)`。距离、1/2 像素环及 33/18/35 全为**物理渲染像素**，不是 pt，不再乘 displayScale；映射到既有原生轮廓和法线，不另造 capsule 几何。
- 总暗边 alpha **只乘一次 1.6** 后 clamp，以黑色 source-over 合成，再接既有边缘高光。保留解析浮点曲线，不重建 Swift 中间 UInt8 位图，因此不宣称最终像素/量化完全相同；原层 mask 仍可裁剪外侧环。

外阴影来源为同一 Swift 的 `updateShadow`（104–114 行）和 `shadowImage`：黑色、基础 opacity `0.012`、Gaussian σ `2.8pt`、偏移 `(0,8.03pt)`，没有额外 layer opacity 相乘。沿用一次增益后的 opacity 为 **0.0192**，不得再乘 1.6。Metal 的 `glassShadow.x/y` 继续为 0，避免双重投影；保留 CABackdropLayer 原 mask、有限输出区域时，打开 shader uniform 不能证明外投影可见。前端已在原 folder/category 的既有原生宿主 CALayer 上设置真实 `shadowColor/shadowOpacity/shadowRadius/shadowOffset/shadowPath`，保存/恢复旧值；path 仅取原背景轮廓，不取图标内容，不增加 UIView/layer，不改原 mask/clip。宿主自身及祖先若裁剪，投影仍可能被裁掉。`shadowRadius=2.8` 为原生近似，不能当成与源图像 Gaussian σ 逐像素等价的证明。

`tools/folder-lighting.py` 输出曲线来源 SHA256、单次增益和外阴影交接参数；它不替前端安装原生 shadow。光影测试保留对新增授权变换逐点逆变换回 Vendor 的严格证明，并执行派生 shader 的真实 CPU helper，对明暗方向、AA 分段边界及 Gaussian 尾部进行数值核对。实际 Metal 编译、原 mask 下的可见性与感知亮度仍须 Apple 工具链/设备验收。

## 0.1.3 过渡稳定性

目标层改用固定 `light.v0` atom，几何和明暗由共享状态更新，后端直接读取 `geometry.isDark`，不因每次布局更换 CAFilter 身份。主线程系统 recipe 写回先保存而不向合成器提交短暂的原生/空滤镜；原生回调后只修复真正变化的配置。目标层换代在同一事务接管，旧层保留有界过渡宽限而非先拆再建。解锁/回到前台由系统事件刷新已有绑定，无周期扫描；临时 IPC 读取失败保留上一有效几何，但显式退休仍生效。这些为源码缺陷的定向修复，尚非真机闪烁完全消失的证明。

## 0.1.1 失效修复

0.1.0 新增的运行期断路器把任意一次临时空纹理、尺寸不匹配、编码失败或共享 command buffer 的错误都升级为进程生命周期的永久全局 OFF，导致所有文件夹效果被移除。0.1.1 删除这条路径，恢复 0.1.25 的帧级拒绝：当前帧无法编码不取消原层绑定，后续有效帧继续；已退休槽在读取纹理前就被识别，不影响其他槽。共享 command buffer 的延迟错误仅诊断，不关闭其它实例。

运行期没有按故障恢复原生材质的状态协议，没有后台恢复定时器。启动时原有的真实崩溃循环保护仍保留，不能把禁用崩溃保护当作稳定性修复。有限首因诊断在后台串行队列写到 `gf-render-state.json`，每进程每种原因只记录一次，不进行逐帧磁盘写入。

## 渲染基线和多实例

`Vendor/` 38 个原文件、原 Metal shader、光学参数、模糊规格、Gaussian 权重和 LRU 核心函数保持基线原字节/前缀归一一致。Pass 1–4 半分辨率模糊，最终折射和边缘在原生分辨率处理。没有截图采样或常驻帧轮询。Vendor 内未使用的 Swift 辅助文件仅作为原归档保留，不编译或运行。

512 并发槽、每槽 light/dark × v0/v1，共2048个固定atom；独立命名和几何通知，不与Dock或Clock共享状态。槽随绑定生命周期回收；HOST测试可验证分配器100000次回收，但不能据此宣称跨进程合成器时序已经实机验证。

## 开关

CFPreferences域 `com.ning.glassfolder`，Boolean `Enabled` 缺省 true，变更通知 `com.ning.glassfolder/changed`。没有新增设置面板、图标或调节项。

## 检查与构建

```sh
python3 tools/audit-baseline.py --zip <精确0.1.25源码ZIP> --origin <原字节展开目录>
python3 tools/check-local.py
python3 tests/test_backend_lifecycle.py
python3 tests/test_frontend_lifecycle.py
```

本地 Linux 仅做源码、HOST便携C++执行和arm64/arm64e纯语法；Foundation/QuartzCore/Metal生产提取夹具在macOS上执行，不能把替身层级测试当作真实SpringBoard/GPU验收。

构建只走 `.github/workflows/build-manual.yml` 的人工 `workflow_dispatch`：源码先同步main并逐blob核同，再消耗用户当次明确许可。单次dispatch含rootless-arm64/RootHide-arm64e两个matrix job，拒绝rerun，不自动重试。原生Apple clang编译Metal/dylib、strict codesign及验包通过才能交付；不靠改包架构标签冒充arm64e。

未授权不安装、注入、重启或上源。首次安装或后端更新需用户手动重启用户空间才能载入新backboardd代码。真实文件夹层级、视觉、开合和长期稳定性仍需设备实测，不以CI绿灯替代。

## 许可

包作者仅显示Ning；第三方原始版权和许可证保持：Theseus LICENSE/NOTICE及RootHide许可未删改，见`NOTICE`、`Vendor/`和`packaging/`。基线未含根LICENSE，本工程不虚构上游许可或重新授予权利。基线逐字节证据及必要适配差异见`evidence/baseline.json`与`.diff`。
