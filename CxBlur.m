// CxBlur.m - same recipe as GBA4iOS: three vImage box blurs (radius 10), saturation 1.8, tint white 0.11 / 0.73.
// Nothing here is live: the picture is made once when the game is paused.
#import "CxBlur.h"
#import <Accelerate/Accelerate.h>
#import "CxControlsView.h"

#define CX_BLUR_SCALE  0.5
#define CX_BLUR_RADIUS 10.0
#define CX_BLUR_SATURATION 1.8

static UIImage *CxFrostImage(UIImage *src) {
    CGImageRef cg = src.CGImage;
    if (!cg) return nil;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo info = (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little;   // BGRA
    CGContextRef a = CGBitmapContextCreate(NULL, w, h, 8, 0, cs, info);
    CGContextRef b = CGBitmapContextCreate(NULL, w, h, 8, 0, cs, info);
    CGColorSpaceRelease(cs);
    if (!a || !b) { if (a) CGContextRelease(a); if (b) CGContextRelease(b); return nil; }
    CGContextDrawImage(a, CGRectMake(0, 0, w, h), cg);

    vImage_Buffer in  = { CGBitmapContextGetData(a), h, w, CGBitmapContextGetBytesPerRow(a) };
    vImage_Buffer out = { CGBitmapContextGetData(b), h, w, CGBitmapContextGetBytesPerRow(b) };
    double input = CX_BLUR_RADIUS * CX_BLUR_SCALE;
    uint32_t box = (uint32_t)floor(input * 3.0 * sqrt(2 * M_PI) / 4 + 0.5);
    if (box % 2 != 1) box += 1;                      // the box must be odd
    vImageBoxConvolve_ARGB8888(&in, &out, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);
    vImageBoxConvolve_ARGB8888(&out, &in, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);
    vImageBoxConvolve_ARGB8888(&in, &out, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);

    double s = CX_BLUR_SATURATION;
    double m[16] = {
        0.0722 + 0.9278 * s, 0.0722 - 0.0722 * s, 0.0722 - 0.0722 * s, 0,
        0.7152 - 0.7152 * s, 0.7152 + 0.2848 * s, 0.7152 - 0.7152 * s, 0,
        0.2126 - 0.2126 * s, 0.2126 - 0.2126 * s, 0.2126 + 0.7873 * s, 0,
        0, 0, 0, 1 };
    int16_t mi[16];
    for (int i = 0; i < 16; i++) mi[i] = (int16_t)round(m[i] * 256);
    vImageMatrixMultiply_ARGB8888(&out, &in, mi, 256, NULL, NULL, kvImageNoFlags);   // result back in a

    CGContextSetRGBFillColor(a, 0.11, 0.11, 0.11, 0.73);
    CGContextFillRect(a, CGRectMake(0, 0, w, h));

    CGImageRef done = CGBitmapContextCreateImage(a);
    CGContextRelease(a); CGContextRelease(b);
    if (!done) return nil;
    UIImage *result = [UIImage imageWithCGImage:done scale:src.scale orientation:UIImageOrientationUp];
    CGImageRelease(done);
    return result;
}

UIImage *CxMakePauseBlur(CGSize size, UIImage *frame, float aspect, UIView *controls) {
    if (size.width < 1 || size.height < 1) return nil;
    if (aspect <= 0.1f) aspect = 4.0f / 3.0f;
    CGRect g = CxGameRectForSize(size);                    // portrait: the part above the controls
    CGFloat vw, vh;
    if (g.size.width / g.size.height > aspect) { vh = g.size.height; vw = vh * aspect; } else { vw = g.size.width; vh = vw / aspect; }

    UIGraphicsBeginImageContextWithOptions(size, YES, CX_BLUR_SCALE);
    [[UIColor blackColor] setFill];
    UIRectFill(CGRectMake(0, 0, size.width, size.height));
    [frame drawInRect:CGRectMake(g.origin.x + (g.size.width - vw) / 2, g.origin.y + (g.size.height - vh) / 2, vw, vh)];
    if (controls) {
        [controls layoutIfNeeded];
        [controls.layer renderInContext:UIGraphicsGetCurrentContext()];   // includes the skin's opacity setting
    }
    UIImage *snap = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return CxFrostImage(snap);
}
