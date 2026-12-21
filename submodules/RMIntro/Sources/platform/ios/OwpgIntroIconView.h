// OwpenGram: the intro tour's picture. Telegram's GL animation (sphere, speedometer, gift, infinity, safe, cloud) is
// replaced by one Lottie icon per page (`owpg_intro_<page>_*.json` in the app's Resources/intro), rendered with
// tlottie into this view's layer. Each icon plays its intro (frames 0-48) once when its page is shown, then loops
// its idle part (48-180, frame 180 == frame 48). The background is transparent, so it works on light and dark.

#import <UIKit/UIKit.h>

@interface OwpgIntroIconView : UIView

// The page whose icon is shown; a new page restarts its intro.
@property (nonatomic) NSInteger page;

// Renders the frame for the current time. Called by the intro's 60 fps timer.
- (void)renderFrame;

// The pages' scroll position relative to `page` (-0.5...0.5 while settling): the icon fades out towards a page change.
- (void)setScrollOffset:(CGFloat)offset;

@end
