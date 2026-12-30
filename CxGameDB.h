// CxGameDB.h - Worker 1. Lazy lookup in the bundled gamedb.plist (built by tools/convert_gamedb.py).
#import <Foundation/Foundation.h>

@interface CxGameInfo : NSObject
@property (nonatomic, copy) NSString *name, *developer, *publisher, *genre;
@property (nonatomic) NSInteger year, maxPlayers;
@end

@interface CxGameDB : NSObject
+ (instancetype)shared;
+ (NSString *)bundledPlistPath;      // nil if gamedb.plist is not in the bundle
+ (NSString *)stamp;                 // "<size>-<mtime>" of the bundled plist ("" if missing); changes when the db changes
- (CxGameInfo *)infoForSerial:(NSString *)serial;   // nil if unknown. Loads the plist on first use.
- (void)unload;                      // frees the in-memory dictionary (it is reloaded on demand)
@end

// Region from the serial prefix, else from a "(USA)" / "(Japan, Asia)" style tag in `name`. nil if unknown.
FOUNDATION_EXPORT NSString *CxRegionForSerial(NSString *serial, NSString *name);
