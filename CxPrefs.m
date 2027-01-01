#import "CxPrefs.h"
#import "Cathode.h"

@implementation CxPrefStore {
    NSString *_path;
    NSMutableDictionary *_values;
    NSDictionary *_defaults;
}
+ (instancetype)shared {
    static CxPrefStore *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [CxPrefStore new]; });
    return s;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _path = [CxRoot() stringByAppendingPathComponent:@"preferences.plist"];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL exists = [fm fileExistsAtPath:_path];
    NSDictionary *saved = exists ? [NSDictionary dictionaryWithContentsOfFile:_path] : nil;
    if (exists && !saved) {                              // damaged: keep it for a look, do not write over it
        NSString *bad = [_path stringByAppendingString:@".bad"];
        [fm removeItemAtPath:bad error:nil];
        [fm moveItemAtPath:_path toPath:bad error:nil];
    }
    _values = saved ? [saved mutableCopy] : [NSMutableDictionary dictionary];
    return self;
}
- (BOOL)write { return [_values writeToFile:_path atomically:YES]; }

- (void)registerDefaults:(NSDictionary *)defaults { @synchronized (self) { _defaults = [defaults copy]; } }
- (id)objectForKey:(NSString *)key { @synchronized (self) { return _values[key] ?: _defaults[key]; } }
- (BOOL)boolForKey:(NSString *)key { id v = [self objectForKey:key]; return [v respondsToSelector:@selector(boolValue)] && [v boolValue]; }
- (double)doubleForKey:(NSString *)key { id v = [self objectForKey:key]; return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0; }
- (NSString *)stringForKey:(NSString *)key { id v = [self objectForKey:key]; return [v isKindOfClass:[NSString class]] ? v : nil; }
- (NSArray *)arrayForKey:(NSString *)key { id v = [self objectForKey:key]; return [v isKindOfClass:[NSArray class]] ? v : nil; }
- (NSDictionary *)dictionaryForKey:(NSString *)key { id v = [self objectForKey:key]; return [v isKindOfClass:[NSDictionary class]] ? v : nil; }
- (void)setObject:(id)value forKey:(NSString *)key {
    // a deep copy: a caller changing its own object later must not change ours behind our back
    id copy = value ? CFBridgingRelease(CFPropertyListCreateDeepCopy(NULL, (__bridge CFPropertyListRef)value, kCFPropertyListImmutable)) : nil;
    if (value && !copy) return;                          // not a property list type
    @synchronized (self) {
        id was = _values[key];
        if (was == copy || [was isEqual:copy]) return;
        if (copy) _values[key] = copy; else [_values removeObjectForKey:key];
        [self write];
    }
}
- (void)setBool:(BOOL)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
- (void)removeObjectForKey:(NSString *)key { [self setObject:nil forKey:key]; }
@end
