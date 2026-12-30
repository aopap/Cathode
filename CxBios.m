#import "CxBios.h"

@implementation CxBiosFile
@end

@implementation CxBios

static NSString *CxBiosRegionGuess(NSString *name) {
    NSString *n = name.lowercaseString;
    // SCPH model numbers: the last digit(s) of the model decide the region
    static NSDictionary *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{ @"1000": @"Japan", @"1001": @"USA", @"1002": @"Europe",
                   @"3000": @"Japan", @"3500": @"Japan", @"4000": @"Japan", @"4001": @"USA",
                   @"5000": @"Japan", @"5500": @"Japan", @"5501": @"USA", @"5502": @"Europe", @"5503": @"Asia",
                   @"7000": @"Japan", @"7001": @"USA", @"7002": @"Europe", @"7003": @"Japan", @"7500": @"Japan",
                   @"7501": @"USA", @"7502": @"Europe", @"9000": @"Japan", @"9001": @"USA", @"9002": @"Europe",
                   @"9003": @"Japan", @"101": @"USA", @"102": @"Europe", @"100": @"Japan" };
    });
    NSRange r = [n rangeOfString:@"scph"];
    if (r.location != NSNotFound) {
        NSString *rest = [n substringFromIndex:r.location + 4];
        NSMutableString *digits = [NSMutableString string];
        for (NSUInteger i = 0; i < rest.length && digits.length < 4; i++) {
            unichar c = [rest characterAtIndex:i];
            if (c >= '0' && c <= '9') [digits appendFormat:@"%C", c]; else break;
        }
        NSString *g = table[digits];
        if (g) return g;
    }
    if ([n containsString:@"usa"] || [n containsString:@"_us"] || [n containsString:@"ntsc-u"]) return @"USA";
    if ([n containsString:@"eur"] || [n containsString:@"pal"]) return @"Europe";
    if ([n containsString:@"jap"] || [n containsString:@"_jp"] || [n containsString:@"ntsc-j"]) return @"Japan";
    return @"Unknown";
}

+ (NSString *)systemDirectoryDisplay { return @"PS1/system"; }

+ (void)scanDir:(NSString *)dir display:(NSString *)display anyBin512:(BOOL)anyBin into:(NSMutableArray *)out seen:(NSMutableSet *)seen {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        NSString *lower = f.lowercaseString;
        NSString *ext = lower.pathExtension;
        if (![ext isEqualToString:@"bin"] && ![ext isEqualToString:@"rom"]) continue;
        NSString *full = [dir stringByAppendingPathComponent:f];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:full isDirectory:&isDir] || isDir) continue;
        unsigned long long size = [[fm attributesOfItemAtPath:full error:nil] fileSize];
        BOOL named = [lower hasPrefix:@"scph"] || [lower hasPrefix:@"psxonpsp"] || [lower hasPrefix:@"openbios"];
        BOOL sized = anyBin && size == 524288ULL;
        if (!named && !sized) continue;
        if ([seen containsObject:lower]) continue;   // same name already found in system/
        [seen addObject:lower];
        CxBiosFile *b = [CxBiosFile new];
        b.name = f; b.path = full; b.folder = display; b.size = size; b.region = CxBiosRegionGuess(f);
        [out addObject:b];
    }
}

+ (NSArray<CxBiosFile *> *)scan {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    [self scanDir:CxDir(@"system") display:@"PS1/system" anyBin512:YES into:out seen:seen];
    [self scanDir:CxRoot() display:@"PS1" anyBin512:NO into:out seen:seen];
    return out;
}

+ (BOOL)hasRealBios { return [self scan].count > 0; }

@end
