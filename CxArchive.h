// CxArchive.h - reads .zip and .7z files and unpacks chosen entries to disk, a piece at a time (no whole file in memory).
#import <Foundation/Foundation.h>

// Each entry: @{ @"index": NSNumber, @"name": path inside the archive, @"size": NSNumber }. Folders are left out.
// nil and *error set when the archive cannot be read.
FOUNDATION_EXPORT NSArray<NSDictionary *> *CxArchiveList(NSString *path, NSString **error);
// destinations: entry index -> full path to write. Entries not listed are skipped. Parent folders must exist.
FOUNDATION_EXPORT BOOL CxArchiveExtract(NSString *path, NSDictionary<NSNumber *, NSString *> *destinations, NSString **error);
