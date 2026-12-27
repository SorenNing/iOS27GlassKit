#!/usr/bin/env python3
"""Static contracts only; no build, device or live compositor required."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1] / 'iOS27Animations/NotificationGlass'
front = (root / 'src/LNNotification.mm').read_text()
ipc = (root / 'src/LNNotificationIPC.h').read_text()
reg = (root / 'backboard/LNBackboardRegister.mm').read_text()
table = (root / 'backboard/GFBackboardRouteTable.h').read_text()

# A list-size capture is incompatible with the card-local surface resolver.
assert 'captureOnly' not in front and 'LNSharedUnder' not in front
assert re.search(r'binding\.groupName\s*=\s*\[NSString stringWithFormat:@LN_GROUP_NAME_FMT,\s*getpid\(\),\s*binding.slot\]', front)
assert 'I27LDNotifSyncOcclusionMask(view, material, notifSubdued)' in front
assert 'I27LDNotifSyncCollapsingContent(view, notifSubdued)' in front
assert 'I27LDNotifHasOverlappingFrontSibling(view)' in front
assert 'CGRectIntersection(rearRect, frontRect)' in front
assert 'frontIndex > rearIndex' in front
assert 'saved.opacity = content.layer.opacity' in front and 'original.layer.opacity = saved.opacity' in front
assert 'content.layer.opacity = 1.0f' not in front
assert 'strcmp(arg, @encode(CGAffineTransform))' in front and 'strcmp(arg, @encode(CGFloat))' in front
assert 'selector == @selector(setSelected:)' in front
assert 'if (sub.hidden) continue;' in front
assert 'if (material.layer.mask == mask) material.layer.mask = nil' in front
assert '[node.layer description]' not in front
roles = front.split('static LNPlatterKind LNIdentifyPlatter(UIView *view) {')[1].split('static BOOL I27LDIsNotifPlatter')[0]
assert all(k in roles for k in ('Kind::Media', 'Kind::LiveActivity', 'Kind::Banner', 'Kind::Card', 'Kind::Summary'))
assert 'owned != view' in roles and 'media == activity' in roles
assert 'CSMediaControlsView' in front and 'MRUNowPlayingView' in front and 'CSActivityItemContentView' in front
assert 'CSAdjunctItemView' in roles and 'NCNotificationListSupplementaryHostingView' in roles
assert 'SBSwitcherAppSuggestionBannerView' in roles and '"_isBanner"' in roles
assert 'view == flashlight || view == camera' in front

# A rejected filter can leave a partially configured, not-yet-active layer.
apply = front.split('static BOOL GFApply(', 2)[2].split('static BOOL GFHasOwnFilters(')[0]
assert apply.index('layer.filters = @[filter]') < apply.index('installed = layer.filters')
assert apply.index('if (!success)') < apply.index('GFRestore(binding)') < apply.index('[CATransaction commit]')
assert 'binding.active || binding.applying' in front
assert 'cached ? state : UINT64_MAX' in front
off = front.split('if (ready == LN_READY_OFF)', 1)[1].split('return;', 1)[0]
assert 'GFRestore(binding)' in off and 'GFRestore(lifecycle.previousBinding)' in off

# A successful CA setter isn't proof of a rendered frame. A timed-out or
# refused request must restore just this admission, never turn all cards off.
backend = (root / 'backboard/GFBackboardRender.mm').read_text()
bridge = (root / 'backboard/GFTheseusClearRenderer.mm').read_text()
renderer = (root.parent / 'LiquidGlassCore/LGBackboardClearRenderer.mm').read_text()
notif = backend.split('static void ExecuteRender(')[1].split('static void ExecuteUIGlassRender(')[0]
assert '~Attempt()' in notif and 'if (!encoded) PublishRenderReceipt' in notif
assert notif.index('attempt{') < notif.index('GFTheseusResolveSurfaceRects')
assert notif.index('GFTheseusRenderToDestinationWithRects') < notif.index('attempt.encoded = true')
assert 'completed.status == MTLCommandBufferStatusCompleted' in notif
assert 'LNGeometryWithEpoch(packed,binding.epoch)' in front and 'LNRenderEpoch(rawPacked)' in backend
assert 'LN_RENDER_RECEIPT_FMT' in front and 'LN_RENDER_RECEIPT_FMT' in backend
assert 'if (live.active && !live.frameConfirmed) LNRenderResult(live, NO)' in front
assert front.index('!LNObserveRender(binding)') < front.index('notify_set_state(binding.token,LNGeometryWithEpoch')
assert 'binding.frameConfirmed ? nil : binding.originalFilters' in apply
assert 'binding.suppressVisualStyling=NO' in front
assert 'if (!binding.frameConfirmed) return;' in front
assert 'LNReleaseSlot(' in front and front.count('LNReleaseSlot(') == 1
assert 'GFTheseusSetActiveStyle' not in backend + bridge
assert 'ReadStyleStatePacked()' in notif and '&resolved,\n                                               packedStyle' in notif
assert 'binding.variant ^= 1U' in front and 'notify_check(gStyleToken' in backend

# Independent settings and exact defaults; check the actual percentage
# denominators, profile isolation and both Regular/Clear paths.
import plistlib
items = plistlib.loads((root.parent / 'Prefs/Resources/NotificationGlass.plist').read_bytes())['items']
defaults = {row['key']: row.get('default') for row in items if 'key' in row}
assert defaults['MilkyEnabled'] is False and defaults['MilkyOpacity'] == 45
assert 'st.milkyEnabled ? st.milkyPct / 100.0f : 0.0f' in bridge
assert 'req.customNotifStyle = req.milky > 0.0f' in bridge
assert 'if (req->customNotifStyle)' in renderer
assert 'LNUnpackStyleState(packedStyle)' in bridge
assert 'LNPackStyleStateEx(jellyPct, milkyPct, blurPct, rimPct, refractPct,' in front
assert 'LNStyleState s = { 60U, 45U, 30U, 60U, 60U, false, true, 0U, true }' in ipc
for key, field, gain, default in (
    ('JellyStrength', 'jellyPct', 'jellyGain', 60),
    ('RefractionStrength', 'refractPct', 'refractionGain', 60),
    ('BlurStrength', 'blurPct', 'blurGain', 30),
    ('RimDarkness', 'rimDarkPct', 'rimGain', 60),
):
    assert defaults[key] == default
    assert f'@"{key}", {default})' in front
    assert f'req.{gain} = st.{field} / {default}.0f;' in bridge
    assert f'req.{gain} != 1.0f' in bridge and f'req->{gain}' in renderer
assert 'if (req.isRegular)' in bridge and 'return LGBackboardRenderClear(' in bridge
assert 'customNotifStyle' not in bridge.split('BOOL GFTheseusRenderUIGlassToDestinationEx(')[1]
assert 'PublishRenderReceipt(' not in backend.split('static void ExecuteUIGlassRender(')[1]

# Notification and UI atoms are published in separate power-of-two tables.
def count(name):
    return int(re.search(r'#define\s+' + name + r'\s+(\d+)', ipc)[1])

capacity = int(re.search(r'kCapacity\s*=\s*(\d+)', table)[1])
assert capacity and not (capacity & (capacity - 1))
assert 'GFBackboardRouteTable notifRoutes;' in reg and 'GFBackboardRouteTable uiGlassRoutes;' in reg
notif = 4 * count('LN_MAX_SLOTS')
ui = 8 * count('LN_UI_RADIUS_COUNT') + 12 + 8 * count('LN_UI_MERGE_GAP_COUNT')
assert max(notif, ui) <= capacity
print(f'PASS notification surfaces and fallback; routes: {notif}/{capacity} notifications, {ui}/{capacity} UI')
