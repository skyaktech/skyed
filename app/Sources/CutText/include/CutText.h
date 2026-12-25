#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Another text, but with a line break in place of one character. It is only for looking at.
///
/// In Objective-C, because Swift can't make a subclass of NSString.
@interface CutText : NSTextStorage
- (instancetype)initWithText:(NSTextStorage *)text;
/// Which character is a line break. None if this is past the end.
@property(nonatomic) NSInteger cut;
/// If this isn't nil, all of the text has it.
@property(nonatomic, nullable) NSParagraphStyle *paragraphStyle;
@end

NS_ASSUME_NONNULL_END
