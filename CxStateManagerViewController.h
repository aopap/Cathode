// CxStateManagerViewController.h - save states, organised per game. Worker 3.
#import <UIKit/UIKit.h>
#import "Cathode.h"

// Root: one row per game that has states.
@interface CxStateManagerViewController : UITableViewController
@end

// One game: thumbnail grid with Auto Save and General sections.
@interface CxGameStatesViewController : UICollectionViewController
@property (nonatomic, copy) NSString *gameKey;
@property (nonatomic, copy) NSString *gameName;
@end
