#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// Returns decoded text/link attributes, or nil for an unsupported/damaged archive.
FOUNDATION_EXPORT NSArray<NSString *> * _Nullable RLDecodeAttributedBody(NSData *data);
/// Decodes only a secure LinkPresentation metadata root and exposes its page URLs.
FOUNDATION_EXPORT NSArray<NSString *> * _Nullable RLDecodeRichLink(NSData *data);
NS_ASSUME_NONNULL_END
