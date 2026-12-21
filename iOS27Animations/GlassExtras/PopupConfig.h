#pragma once
#import "Integrated/LiquidAlert/LiquidAlertConfig.h"
// The standalone domain can already contain Enabled=1. Never treat it as
// permission to enable the integrated feature, even on the fallback path.
#undef LA_DEFAULT_ENABLED
#undef LA_KEY_ENABLED
#undef LA_SNAPSHOT_PATH
#define LA_DEFAULT_ENABLED NO
#define LA_KEY_ENABLED @"PopupGlassEnabled"
#define LA_SNAPSHOT_PATH @"/var/mobile/Library/Accessibility/iOS27Animations-alert.plist"
