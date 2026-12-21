#import "Bridge.h"

static BOOL gNGDockEnabled = YES;

void NGPreferencesReload(void) {
    NSDictionary *data = NGReadPreferences();
    id dk = data[@"enabledDock"];
    gNGDockEnabled = [dk isKindOfClass:NSNumber.class] ? [dk boolValue] : YES;
}
BOOL NGDockEnabled(void) { return gNGDockEnabled; }
void NGRefreshAll(void) { NGRefreshDocks(); }
