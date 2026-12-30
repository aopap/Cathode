// CxImport.h - sorting of received files. All of this is for background threads (it asks the main thread for library facts).
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *CxImportTempDir(void);              // where files wait while they arrive
FOUNDATION_EXPORT unsigned long long CxImportFreeSpace(void);
FOUNDATION_EXPORT BOOL CxImportSafeName(NSString *name);
FOUNDATION_EXPORT BOOL CxImportIsArchive(NSString *name);       // .zip or .7z
// @{ folder, exists, suggestion: a free name } or @{ error }.
FOUNDATION_EXPORT NSDictionary *CxImportCheck(NSString *name, unsigned long long size);
// Moves or unpacks `path`. mode: ask | replace | skip | rename (archives: keep both).
// @{ saved, skipped, notes, folder } or @{ error }. @{ conflicts } means nothing was done and `path` is still there.
FOUNDATION_EXPORT NSDictionary *CxImportFile(NSString *path, NSString *name, NSString *mode);
