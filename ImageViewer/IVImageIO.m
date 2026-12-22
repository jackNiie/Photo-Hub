#import "IVImageIO.h"
#import <ImageIO/ImageIO.h>
#import <stdlib.h>

// MARK: - 启动自保：关掉 Metal 调试层
//
// 背景：这台机器的 Intel Xe 显卡在「Metal API Validation」开启时，CoreAnimation 的
// 渲染管线会编译失败（日志：Compiler failed to build request / Xe compiler unsupported
// serialized request），随后 CA 直接 abort 整个进程——表现出来就是多选一批图片后
// Thread N: abort with payload，或者 EXC_BAD_ACCESS，看着像多线程 bug，其实是显卡驱动。
//
// Xcode 在方案里勾了 Metal API Validation 就会给进程塞 MTL_DEBUG_LAYER=1。这个构造器
// 在 main 之前把调试层关掉，保证不管从哪儿启动、方案怎么配，都不会踩到这个坑。
// 真需要校验时，启动前加 IV_ALLOW_METAL_VALIDATION=1 即可放行。
__attribute__((constructor))
static void IVDisableMetalDebugLayer(void) {
    const char *allow = getenv("IV_ALLOW_METAL_VALIDATION");
    if (allow && allow[0] == '1') { return; }
    setenv("MTL_DEBUG_LAYER", "0", 1);
}

static NSString *IVDescribeException(id exception) {
    if ([exception isKindOfClass:[NSException class]]) {
        NSException *ex = (NSException *)exception;
        return [NSString stringWithFormat:@"%@ | %@", ex.name, ex.reason ?: @"(no reason)"];
    }
    return [NSString stringWithFormat:@"%@", exception];
}

CGImageRef IVCreateThumbnail(NSURL *url, NSUInteger maxPixel, NSString **outError) {
    CGImageRef result = NULL;
    @try {
        if (!url.isFileURL) {
            if (outError) *outError = @"不是本地文件 URL";
            return NULL;
        }
        NSDictionary *openOptions = @{
            (__bridge NSString *)kCGImageSourceShouldCache : @NO
        };
        CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url,
                                                            (__bridge CFDictionaryRef)openOptions);
        if (source == NULL) {
            if (outError) *outError = @"ImageIO 无法识别该文件";
            return NULL;
        }

        NSDictionary *thumbOptions = @{
            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageIfAbsent : @YES,
            (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize : @(MAX(maxPixel, (NSUInteger)16)),
            (__bridge NSString *)kCGImageSourceShouldCacheImmediately : @YES
        };
        result = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)thumbOptions);
        CFRelease(source);

        if (result == NULL && outError) *outError = @"无法生成缩略图";
    } @catch (NSException *ex) {
        if (outError) *outError = IVDescribeException(ex);
        result = NULL;
    } @catch (id ex) {
        if (outError) *outError = IVDescribeException(ex);
        result = NULL;
    }
    return result;
}

NSDictionary *IVCopyImageProperties(NSURL *url, NSString **outError) {
    NSDictionary *result = nil;
    @try {
        if (!url.isFileURL) {
            if (outError) *outError = @"不是本地文件 URL";
            return nil;
        }
        CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
        if (source == NULL) {
            if (outError) *outError = @"ImageIO 无法识别该文件";
            return nil;
        }
        CFDictionaryRef properties = CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
        CFRelease(source);
        if (properties != NULL) {
            result = (__bridge_transfer NSDictionary *)properties;
        } else if (outError) {
            *outError = @"读取图片属性失败";
        }
    } @catch (NSException *ex) {
        if (outError) *outError = IVDescribeException(ex);
        result = nil;
    } @catch (id ex) {
        if (outError) *outError = IVDescribeException(ex);
        result = nil;
    }
    return result;
}

NSImage *IVCreateNSImage(NSURL *url, NSString **outError) {
    NSImage *result = nil;
    @try {
        result = [[NSImage alloc] initWithContentsOfURL:url];
        if (result == nil && outError) *outError = @"无法解码该图片";
    } @catch (NSException *ex) {
        if (outError) *outError = IVDescribeException(ex);
        result = nil;
    } @catch (id ex) {
        if (outError) *outError = IVDescribeException(ex);
        result = nil;
    }
    return result;
}
