// CxStates.h - extra helpers on top of the CxStates contract in Cathode.h (file layout: states/<key>/<id>.state + <id>.jpg)
#import "Cathode.h"

@interface CxStates (Files)
+ (NSString *)directoryForKey:(NSString *)key;                         // creates states/<key>
+ (NSString *)newIDForKind:(NSString *)kind key:(NSString *)key;       // kind = @"auto" | @"general"; unique id
+ (NSString *)statePathForID:(NSString *)stateID key:(NSString *)key;
+ (NSString *)thumbPathForID:(NSString *)stateID key:(NSString *)key;
+ (BOOL)writeThumbnail:(UIImage *)image forID:(NSString *)stateID key:(NSString *)key;   // JPEG 0.7
+ (void)pruneAutoStatesForKey:(NSString *)key keep:(NSUInteger)keep;   // deletes the oldest auto states
+ (void)migrateLegacyStates;                                           // states/<key>.st0..st4 -> new layout, runs once
@end
