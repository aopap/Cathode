// CxCovers.h - Worker 1. Cover lookup / download. CxCoverForGame() itself is declared in Cathode.h.
#import "Cathode.h"

// Posted on the main queue when a cover finished loading or downloading. object = game key,
// or nil meaning "anything may have changed" (retry, delete, rename in the cover manager).
FOUNDATION_EXPORT NSString *const CxCoverDidUpdateNotification;

// Pull-to-refresh: forget games whose cover was not found / download failed so they are tried again.
FOUNDATION_EXPORT void CxCoversRetryFailed(void);
// Drop cached thumbnail + negative state for one key (nil = everything).
FOUNDATION_EXPORT void CxCoversInvalidate(NSString *keyOrNil);
// Downscaled decode with ImageIO (never decodes the full image). nil if unreadable. Safe on any thread.
FOUNDATION_EXPORT UIImage *CxThumbnailAtPath(NSString *path, CGFloat maxPixel);

// Existing cover files (absolute paths) in covers/ named after the game key: <key>.jpg|.jpeg|.png
FOUNDATION_EXPORT NSArray<NSString *> *CxCoverFilesForKey(NSString *key);
// Renames/moves the image at coverPath to covers/<g.key>.<ext>. Any other covers/<key>.* is removed first, so call this
// only after the user confirmed overwriting (check CxCoverFilesForKey first). Invalidates the cover cache.
FOUNDATION_EXPORT BOOL CxAssignCover(NSString *coverPath, CxGame *g, NSError **err);
