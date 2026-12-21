#import "Bridge.h"

// The combined product has no Settings pane or persisted on/off switch.
// Other frontend safety gates (renderer readiness and native fallback) remain upstream.
BOOL NGDockEnabled(void) { return YES; }
void NGPreferencesReload(void) {}
void NGRefreshAll(void) { NGRefreshDocks(); }
