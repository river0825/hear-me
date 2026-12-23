#import "HearMeObjC.h"

NSError *HMCatchException(void (NS_NOESCAPE ^block)(void)) {
    @try {
        block();
        return nil;
    } @catch (NSException *e) {
        NSString *reason = [NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""];
        return [NSError errorWithDomain:@"HearMe.NSException" code:1 userInfo:@{NSLocalizedDescriptionKey: reason}];
    }
}
