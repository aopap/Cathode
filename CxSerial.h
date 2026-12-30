// CxSerial.h - Worker 1. Reads the game serial from a PS1 disc image (including inside .chd).
#import <Foundation/Foundation.h>

// Serial like @"SLUS-00776" (or @"MANIAEXE" for homebrew). nil if unsupported (.pbp .exe) or unreadable.
// Synchronous and potentially slow (disk I/O): call from a background queue only.
FOUNDATION_EXPORT NSString *CxSerialForPath(NSString *path);

// "SLUS_007.76;1" / "SLUS_007.76" / "MANIA.EXE;1"  ->  "SLUS-00776" / "SLUS-00776" / "MANIAEXE"
FOUNDATION_EXPORT NSString *CxNormalizeSerial(NSString *bootFileName);

// Absolute paths of every file that belongs to the image, main file first.
// .cue -> the cue plus every FILE it references; .m3u -> the m3u plus the files of each entry; others -> just the file.
// Only files that exist are returned.
FOUNDATION_EXPORT NSArray<NSString *> *CxImageFilesForPath(NSString *path);
