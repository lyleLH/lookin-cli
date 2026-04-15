#ifdef SHOULD_COMPILE_LOOKIN_SERVER

#import "LKS_MultiplatformAdapter.h"

@implementation LKS_MultiplatformAdapter

#if TARGET_OS_IPHONE
+ (UIWindow *)keyWindow { return nil; }
+ (NSArray<UIWindow *> *)allWindows { return @[]; }
#endif

+ (CGRect)mainScreenBounds {
#if TARGET_OS_IPHONE
    return UIScreen.mainScreen.bounds;
#else
    return NSScreen.mainScreen.frame;
#endif
}

+ (CGFloat)mainScreenScale {
#if TARGET_OS_IPHONE
    return UIScreen.mainScreen.scale;
#else
    return NSScreen.mainScreen.backingScaleFactor;
#endif
}

+ (BOOL)isiPad { return NO; }

@end

#endif
