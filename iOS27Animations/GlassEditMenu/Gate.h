#pragma once
#import <Foundation/Foundation.h>
// Main-thread preference snapshot; hooks perform no preference I/O.
BOOL I27EMEnabled(void);
void I27EMStartGate(void);
void I27EMApplyEnabledChange(void);
