// CxCards.h - PS1 memory card model (128 KB raw cards), card file lookup. Worker 3.
#import <UIKit/UIKit.h>
#import "Cathode.h"

#define CxCardBytes 131072

@interface CxCardSave : NSObject
@property (nonatomic) int firstBlock;                       // 1...15
@property (nonatomic, copy) NSArray<NSNumber *> *chain;     // block numbers, first one first
@property (nonatomic, copy) NSString *title;                // decoded from the save header (Shift-JIS)
@property (nonatomic, copy) NSString *code;                 // directory file name, e.g. BASLUS-00006TEKKEN
@property (nonatomic) int blocks;
@property (nonatomic, strong) UIImage *icon;                // first icon frame, 3x scaled with hard pixels
@end

// In-memory copy of one card file. Changes only reach the disk when -writeToDisk: is called.
@interface CxCard : NSObject
+ (instancetype)cardWithPath:(NSString *)path error:(NSString **)error;   // nil + message if missing or not 128 KB
+ (NSData *)blankCardData;
+ (BOOL)createBlankCardAtPath:(NSString *)path;
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) BOOL formatted;                           // header frame starts with "MC"
@property (nonatomic, readonly) NSArray<CxCardSave *> *saves;
@property (nonatomic, readonly) int freeBlocks;                           // of 15
- (BOOL)deleteSave:(CxCardSave *)save;
- (void)format;
- (BOOL)transferSave:(CxCardSave *)save toCard:(CxCard *)dest error:(NSString **)error;   // changes dest in memory only
- (BOOL)writeToDisk:(NSString **)error;
@end

#pragma mark - Card files

@interface CxCardFiles : NSObject
// Every card lives in cards/<name>.mcr. A per-game card is simply the card whose name is the game key.
// each: @{@"path", @"name" (file name without extension = the id used in "shared:<name>"), @"title" (game name if the name is a library key, else name)}
// sorted by title
+ (NSArray<NSDictionary *> *)allCards;
+ (NSString *)pathForName:(NSString *)name;                               // cards/<clean name>.mcr (not created)
+ (NSString *)createCardNamed:(NSString *)name error:(NSString **)error;  // blank card, returns path
+ (NSString *)displayNameForPath:(NSString *)path;
// Deletes the card file. Any port mode that points at it falls back to its default (Card 1 per-game, Card 2 none).
+ (BOOL)deleteCardAtPath:(NSString *)path error:(NSString **)error;
@end

// Moves saves/<key>.srm (128 KB cards) to cards/<key>.mcr, never overwriting. Runs once per launch; safe to call early.
// YES while a player screen is on screen; card files must not be modified then.
FOUNDATION_EXPORT BOOL CxCardsLocked(void);
// Asks for a name and creates a blank card. done(path) is called on success.
FOUNDATION_EXPORT void CxPromptNewCard(UIViewController *host, void (^done)(NSString *path));
FOUNDATION_EXPORT NSString *CxSJISString(const uint8_t *p, int n);
FOUNDATION_EXPORT UIImage *CxCardIconImage(const uint8_t *blk);

#pragma mark - Shared dark-UI helpers (used by all Worker 3 screens)

// All of these follow the theme (CxIsLight); screens re-style on CxPrefsDidChangeNotification.
FOUNDATION_EXPORT UIColor *CxUIBackground(void);        // CxBackColor
FOUNDATION_EXPORT UIColor *CxUICellColor(void);         // CxCellColor
FOUNDATION_EXPORT UIColor *CxUISecondaryText(void);
FOUNDATION_EXPORT void CxUIStyleHeaderFooter(UIView *headerFooterView);
FOUNDATION_EXPORT void CxUIStyleTable(UITableView *tv);
FOUNDATION_EXPORT void CxUIStyleCell(UITableViewCell *cell);
// Dark navigation bar, and a Done button when this controller is the root of a modally presented navigation controller.
FOUNDATION_EXPORT void CxUIPrepareController(UIViewController *vc);
FOUNDATION_EXPORT void CxUIAlert(UIViewController *host, NSString *title, NSString *message);
FOUNDATION_EXPORT void CxUIConfirm(UIViewController *host, NSString *title, NSString *message, NSString *actionTitle, BOOL destructive, void (^go)(void));
