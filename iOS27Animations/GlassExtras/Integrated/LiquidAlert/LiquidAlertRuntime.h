#ifndef LIQUID_ALERT_RUNTIME_H
#define LIQUID_ALERT_RUNTIME_H

#import <Foundation/Foundation.h>
#import "LiquidAlertConfig.h"

#ifdef __cplusplus
extern "C" {
#endif

LAConfig LAGetConfig(void);
void LAReloadConfig(void);
void LAWriteConfigSnapshot(NSDictionary *dict);

#ifdef __cplusplus
}
#endif

#endif /* LIQUID_ALERT_RUNTIME_H */
