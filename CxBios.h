// CxBios.h - finds BIOS files for the Bios settings page. Worker 3.
#import <Foundation/Foundation.h>
#import "Cathode.h"

@interface CxBiosFile : NSObject
@property (nonatomic, copy) NSString *name;      // file name, e.g. scph1001.bin
@property (nonatomic, copy) NSString *path;      // absolute path
@property (nonatomic, copy) NSString *folder;    // display path, e.g. PS1/system
@property (nonatomic) unsigned long long size;   // bytes
@property (nonatomic, copy) NSString *region;    // guess from the name, e.g. @"USA"; @"Unknown" if not guessable
@end

@interface CxBios : NSObject
+ (NSArray<CxBiosFile *> *)scan;      // system/ first, then the library root (named scph*.bin only)
+ (BOOL)hasRealBios;                  // scan.count > 0
+ (NSString *)systemDirectoryDisplay; // "PS1/system"
@end
