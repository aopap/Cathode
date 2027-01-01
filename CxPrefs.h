// CxPrefs.h - the app's preferences, kept in Documents/preferences.plist next to the core's options.plist.
// Same method names as the parts of NSUserDefaults the app used. Every change is written at once.
#import <Foundation/Foundation.h>

@interface CxPrefStore : NSObject
+ (instancetype)shared;
- (void)registerDefaults:(NSDictionary *)defaults;     // used when a key is not set; never written to the file
- (id)objectForKey:(NSString *)key;
- (BOOL)boolForKey:(NSString *)key;
- (double)doubleForKey:(NSString *)key;
- (NSString *)stringForKey:(NSString *)key;
- (NSArray *)arrayForKey:(NSString *)key;
- (NSDictionary *)dictionaryForKey:(NSString *)key;
- (void)setObject:(id)value forKey:(NSString *)key;    // nil removes
- (void)setBool:(BOOL)value forKey:(NSString *)key;
- (void)removeObjectForKey:(NSString *)key;
@end
