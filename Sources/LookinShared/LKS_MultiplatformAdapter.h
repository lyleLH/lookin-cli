#ifdef SHOULD_COMPILE_LOOKIN_SERVER

#import <Foundation/Foundation.h>

#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#else
#import <AppKit/AppKit.h>
#endif

NS_ASSUME_NONNULL_BEGIN

@interface LKS_MultiplatformAdapter : NSObject
#if TARGET_OS_IPHONE
+ (UIWindow *)keyWindow;
+ (NSArray<UIWindow *> *)allWindows;
#endif
+ (CGRect)mainScreenBounds;
+ (CGFloat)mainScreenScale;
+ (BOOL)isiPad;
@end

NS_ASSUME_NONNULL_END

#endif
