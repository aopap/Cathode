// CxLayoutEditor.h - the skin layout editor: place buttons from a tray, move / resize them, save as a normal skin.
#import <UIKit/UIKit.h>

// Full-screen editor to present modally. Starts from the skin in use when that skin is editable (made by the editor),
// otherwise from the default layout. Saving writes Documents/skins/<name> and switches to it.
FOUNDATION_EXPORT UIViewController *CxMakeLayoutEditorVC(void);
