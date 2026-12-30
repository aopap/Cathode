// CxCheatsScreen.h - helpers for the Cheats page of the settings panel.
#import <UIKit/UIKit.h>
#import "Cathode.h"

FOUNDATION_EXPORT NSString *CxCheatTitle(NSString *databaseName);          // without the database's category and note
FOUNDATION_EXPORT NSString *CxCheatsImport(CxGame *game);                  // adds the game's database cheats (off); returns a report
FOUNDATION_EXPORT UIView *CxMakeCheatEditView(CGSize size, NSString *name, NSString *code, UIViewController *host,
                                              void (^save)(NSString *name, NSString *code));
