#import "include/ArchiveDecoder.h"
#import <LinkPresentation/LinkPresentation.h>

static const NSUInteger RLMaximumArchiveBytes = 2 * 1024 * 1024;

NSArray<NSString *> *RLDecodeAttributedBody(NSData *data) {
    if (data.length == 0 || data.length > RLMaximumArchiveBytes) return nil;
    @try {
        id root = nil;
        const unsigned char *bytes = data.bytes;
        // Legacy archives are handled by the bounded pure Swift parser. Never
        // instantiate classes through NSUnarchiver, even behind a root check.
        BOOL typed = data.length >= 13 && bytes[0] == 4 && bytes[1] == 11 &&
            (memcmp(bytes + 2, "streamtyped", 11) == 0 || memcmp(bytes + 2, "typedstream", 11) == 0);
        if (typed) {
            return nil;
        } else {
            NSError *error = nil;
            NSSet *classes = [NSSet setWithObjects:NSAttributedString.class, NSMutableAttributedString.class,
                NSString.class, NSMutableString.class, NSDictionary.class, NSMutableDictionary.class,
                NSArray.class, NSMutableArray.class, NSNumber.class, NSURL.class, NSData.class, nil];
            root = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:data error:&error];
            if (error) return nil;
        }
        if (![root isKindOfClass:NSAttributedString.class]) return nil;
        NSAttributedString *body = root;
        NSMutableArray<NSString *> *strings = [NSMutableArray arrayWithObject:body.string];
        [body enumerateAttribute:@"NSLink" inRange:NSMakeRange(0, body.length) options:0
                      usingBlock:^(id value, NSRange range, BOOL *stop) {
            if ([value isKindOfClass:NSURL.class]) [strings addObject:[value absoluteString]];
            else if ([value isKindOfClass:NSString.class]) [strings addObject:value];
        }];
        return strings;
    } @catch (NSException *exception) {
        // No archive contents or exception text is retained or logged.
        return nil;
    }
}

NSArray<NSString *> *RLDecodeRichLink(NSData *data) {
    if (data.length == 0 || data.length > RLMaximumArchiveBytes) return nil;
    @try {
        NSError *error = nil;
        LPLinkMetadata *metadata = [NSKeyedUnarchiver unarchivedObjectOfClass:LPLinkMetadata.class
            fromData:data error:&error];
        if (error || !metadata) return nil;
        // Prefer the sender's original URL, keeping exact-URL identity intact.
        NSURL *url = metadata.originalURL ?: metadata.URL;
        return url ? @[url.absoluteString] : @[];
    } @catch (NSException *exception) {
        return nil;
    }
}
