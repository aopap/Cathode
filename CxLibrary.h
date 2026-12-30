// CxLibrary.h - Worker 1. Library model (class CxLibrary itself is declared in Cathode.h).
// Import this file (it imports Cathode.h) when you need the extras below.
#import "Cathode.h"

// Extra metadata on CxGame (kept out of the contract; stored with an associated object).
@interface CxGame (CxLibraryExtras)
@property (nonatomic) NSInteger players;      // max players from gamedb, 0 = unknown
@end

// Management operations used by the library UI. All must be called on the main thread.
@interface CxLibrary (Manage)
- (void)renameGame:(CxGame *)g to:(NSString *)newNameOrNil;   // display name only; nil/empty restores gamedb/file name
- (BOOL)deleteGame:(CxGame *)g withSaves:(BOOL)saves error:(NSError **)err;   // saves = also saves/<key>.* and states/<key>/
- (BOOL)moveGame:(CxGame *)g toFolder:(NSString *)absFolder error:(NSError **)err; // moves every file of the image
@end

// YES for system saves states covers cards screenshots cache (case-insensitive). Only meaningful for top-level folders.
FOUNDATION_EXPORT BOOL CxIsReservedFolderName(NSString *name);

// Theme helpers built on CxBackColor/CxCellColor/CxTextColor (light and dark).
FOUNDATION_EXPORT UIColor *CxAltRowColor(void);          // alternate row shading
FOUNDATION_EXPORT UIColor *CxAccentColor(void);          // highlight for the last played game (text / border)
FOUNDATION_EXPORT UIColor *CxSelectionColor(void);       // blue "current game" row
FOUNDATION_EXPORT UIColor *CxSecondaryTextColor(void);
FOUNDATION_EXPORT UIColor *CxLineColor(void);
FOUNDATION_EXPORT UIColor *CxHeaderColor(void);          // list column header row
FOUNDATION_EXPORT void     CxApplyNavBarTheme(UINavigationBar *bar);
// Template icons drawn in code: list grid search folder folderplus gear disc. Size in points.
FOUNDATION_EXPORT UIImage *CxLibraryIcon(NSString *kind, CGFloat size);
