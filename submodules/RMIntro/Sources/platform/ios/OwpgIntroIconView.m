#import "OwpgIntroIconView.h"

#import <QuartzCore/QuartzCore.h>
#import <TLottieBinding/TLottieAnimation.h>

// Every icon: intro 0-48 once, then the idle loop 48..end (the last frame + 1 equals frame 48). Frame 48 is also the
// still picture for Reduce Motion; frame 0 is empty (the icon pops in from scale 0).
static const int32_t OwpgIntroIdleStartFrame = 48;

// Page order of the tour (RMIntroViewController's _headlines): Title1, Title2, Title6, Title3, Title4, Title5.
static NSString *OwpgIntroIconName(NSInteger page) {
    switch (page) {
        case 0: return @"owpg_intro_0_logo";
        case 1: return @"owpg_intro_1_fast";
        case 2: return @"owpg_intro_2_open";
        case 3: return @"owpg_intro_3_server";
        case 4: return @"owpg_intro_4_private";
        case 5: return @"owpg_intro_5_all_in_one";
        default: return nil;
    }
}

@interface OwpgIntroIconView ()
{
    CALayer *_contentLayer;
    NSMutableDictionary<NSNumber *, id> *_animations;

    NSInteger _shownPage;
    CFTimeInterval _startTime;
    int32_t _renderedFrame;

    CGContextRef _context;
    int32_t _pixelWidth;
    int32_t _pixelHeight;
}
@end

@implementation OwpgIntroIconView

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self != nil)
    {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = false;
        self.userInteractionEnabled = false;

        _contentLayer = [[CALayer alloc] init];
        _contentLayer.contentsGravity = kCAGravityResizeAspect;
        _contentLayer.frame = self.bounds;
        [self.layer addSublayer:_contentLayer];

        _animations = [[NSMutableDictionary alloc] init];
        _shownPage = -1;
        _renderedFrame = -1;
    }
    return self;
}

- (void)dealloc
{
    if (_context != NULL) {
        CGContextRelease(_context);
    }
}

- (void)layoutSubviews
{
    [super layoutSubviews];

    [CATransaction begin];
    [CATransaction setDisableActions:true];
    _contentLayer.frame = self.bounds;
    [CATransaction commit];
}

- (TLottieAnimation *)animationForPage:(NSInteger)page
{
    NSNumber *key = @(page);
    id cached = _animations[key];
    if (cached != nil) {
        return [cached isKindOfClass:[TLottieAnimation class]] ? cached : nil;
    }

    NSString *name = OwpgIntroIconName(page);
    NSString *path = name != nil ? [[NSBundle mainBundle] pathForResource:name ofType:@"json"] : nil;
    NSData *data = path != nil ? [NSData dataWithContentsOfFile:path] : nil;
    TLottieAnimation *animation = nil;
    if (data != nil) {
        animation = [[TLottieAnimation alloc] initWithData:data fitzModifier:TLottieFitzModifierNone colorReplacements:nil];
    }
    _animations[key] = animation != nil ? animation : [NSNull null];
    return animation;
}

- (void)setScrollOffset:(CGFloat)offset
{
    CGFloat opacity = MAX(0.0, MIN(1.0, 1.0 - fabs(offset) * 2.0));
    [CATransaction begin];
    [CATransaction setDisableActions:true];
    _contentLayer.opacity = (float)opacity;
    [CATransaction commit];
}

- (int32_t)frameForAnimation:(TLottieAnimation *)animation time:(CFTimeInterval)time
{
    int32_t frameCount = MAX(1, animation.frameCount);
    int32_t idleStart = MIN(OwpgIntroIdleStartFrame, frameCount - 1);
    if (UIAccessibilityIsReduceMotionEnabled()) {
        return idleStart;
    }
    double frameRate = animation.frameRate > 0 ? (double)animation.frameRate : 60.0;
    int64_t elapsed = (int64_t)(MAX(0.0, time - _startTime) * frameRate);
    if (elapsed <= idleStart) {
        return (int32_t)elapsed;
    }
    int64_t loopLength = frameCount - idleStart;
    if (loopLength <= 0) {
        return idleStart;
    }
    return idleStart + (int32_t)((elapsed - idleStart) % loopLength);
}

- (void)renderFrame
{
    bool pageChanged = _shownPage != _page;
    if (!pageChanged && _contentLayer.opacity <= 0.0f) {
        // Faded out in the middle of a swipe.
        return;
    }

    CFTimeInterval time = CACurrentMediaTime();
    if (pageChanged) {
        _shownPage = _page;
        _startTime = time;
        _renderedFrame = -1;
    }

    TLottieAnimation *animation = [self animationForPage:_page];
    if (animation == nil) {
        _contentLayer.contents = nil;
        return;
    }

    CGFloat scale = self.traitCollection.displayScale;
    if (scale < 1.0) {
        scale = 2.0;
    }
    int32_t pixelWidth = (int32_t)ceil(self.bounds.size.width * scale);
    int32_t pixelHeight = (int32_t)ceil(self.bounds.size.height * scale);
    if (pixelWidth <= 0 || pixelHeight <= 0) {
        return;
    }

    int32_t frame = [self frameForAnimation:animation time:time];
    if (frame == _renderedFrame && pixelWidth == _pixelWidth && pixelHeight == _pixelHeight) {
        return;
    }

    if (_context == NULL || pixelWidth != _pixelWidth || pixelHeight != _pixelHeight) {
        if (_context != NULL) {
            CGContextRelease(_context);
            _context = NULL;
        }
        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        // Premultiplied 0xAARRGGBB words (B,G,R,A bytes), the layout tlottie renders.
        _context = CGBitmapContextCreate(NULL, pixelWidth, pixelHeight, 8, pixelWidth * 4, colorSpace, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        CGColorSpaceRelease(colorSpace);
        if (_context == NULL) {
            return;
        }
        _pixelWidth = pixelWidth;
        _pixelHeight = pixelHeight;
    }

    uint8_t *buffer = (uint8_t *)CGBitmapContextGetData(_context);
    int32_t bytesPerRow = (int32_t)CGBitmapContextGetBytesPerRow(_context);
    memset(buffer, 0, (size_t)bytesPerRow * (size_t)pixelHeight);
    [animation renderFrameWithIndex:frame into:buffer width:pixelWidth height:pixelHeight bytesPerRow:bytesPerRow];

    CGImageRef image = CGBitmapContextCreateImage(_context);
    [CATransaction begin];
    [CATransaction setDisableActions:true];
    _contentLayer.contents = (__bridge id)image;
    [CATransaction commit];
    CGImageRelease(image);

    _renderedFrame = frame;
}

@end
