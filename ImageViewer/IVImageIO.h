#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// 这一层的存在只为一件事：给 ImageIO / AppKit 的调用套上 @try/@catch。
/// Objective-C 异常一旦在后台线程逃出去，运行时会直接 terminate 进程（SIGABRT），
/// 表现为 "Thread N: abort with payload" 或者 EXC_BAD_ACCESS + _Unwind_RaiseException。
/// Swift 无法捕获 ObjC 异常，所以必须回到 ObjC 里兜住，把它变成 nil + 错误描述。

/// 生成缩略图（优先使用文件内嵌缩略图，没有才完整解码）。返回的对象由调用方持有。
CF_RETURNS_RETAINED CGImageRef _Nullable IVCreateThumbnail(NSURL *url,
                                                           NSUInteger maxPixel,
                                                           NSString *_Nullable *_Nullable outError);

/// 读取图片属性（宽高 / 色彩模型 / 位深 / DPI），返回的对象由调用方持有。
NSDictionary *_Nullable IVCopyImageProperties(NSURL *url, NSString *_Nullable *_Nullable outError);

/// 在主线程用 NSImage 打开整图，保留 EXIF 方向与色彩配置。
NSImage *_Nullable IVCreateNSImage(NSURL *url, NSString *_Nullable *_Nullable outError);

NS_ASSUME_NONNULL_END
