// CxCardEditorViewController.h - two memory cards side by side. Worker 3.
#import <UIKit/UIKit.h>
#import "Cathode.h"

@interface CxCardEditorViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@end

// Pick any card in cards/ (per-game or shared); also offers "New Card..." and swipe-to-delete.
@interface CxCardPickerViewController : UITableViewController
@property (nonatomic, copy) void (^onPick)(NSString *path);
@property (nonatomic, copy) void (^onDelete)(NSString *path);   // a card file was deleted from the picker
@end
