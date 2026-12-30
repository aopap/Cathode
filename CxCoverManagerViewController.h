// CxCoverManagerViewController.h - Worker 1. Create it with CxMakeCoverManagerVC() (declared in Cathode.h).
#import <UIKit/UIKit.h>
#import "Cathode.h"

// Shared base: a themed list of the files in covers/ with async thumbnails.
@interface CxCoverListBase : UITableViewController
@property (nonatomic, copy) NSArray<NSString *> *files;       // currently shown (after the search filter)
- (void)reloadFiles;
- (NSString *)pathAt:(NSInteger)i;
- (void)applyTheme;
@end

@interface CxCoverManagerViewController : CxCoverListBase
@end

// Modal pickers (wrap them in a UINavigationController). The callback runs after the picker was dismissed.
@interface CxCoverPickerViewController : CxCoverListBase      // lists the files in covers/
@property (nonatomic, copy) void (^onPick)(NSString *coverPath);
@end

@interface CxGamePickerViewController : UITableViewController   // lists library games, searchable
@property (nonatomic, copy) void (^onPick)(CxGame *game);
@end

// Presents the standard "Choose Cover" flow for a game from `host` (picker -> confirm overwrite -> rename to the key).
FOUNDATION_EXPORT void CxPresentChooseCover(UIViewController *host, CxGame *game);
