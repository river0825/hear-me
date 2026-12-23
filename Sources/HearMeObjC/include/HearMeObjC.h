#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// Runs `block`; returns the NSException it raised as an NSError, or nil. AVAudioEngine raises Objective-C
/// exceptions (format mismatch when the input device changes) that Swift cannot catch and that would end the app.
NSError *_Nullable HMCatchException(void (NS_NOESCAPE ^block)(void));
NS_ASSUME_NONNULL_END
