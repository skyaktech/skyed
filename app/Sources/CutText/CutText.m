#import "CutText.h"

@interface CutString : NSString
@property(nonatomic) NSString *text;
@property(nonatomic) NSUInteger cut;
@end

@implementation CutString

- (NSUInteger)length {
  return self.text.length;
}

- (unichar)characterAtIndex:(NSUInteger)index {
  return index == self.cut ? '\n' : [self.text characterAtIndex:index];
}

- (void)getCharacters:(unichar *)buffer range:(NSRange)range {
  [self.text getCharacters:buffer range:range];
  if (NSLocationInRange(self.cut, range)) buffer[self.cut - range.location] = '\n';
}

@end

@implementation CutText {
  NSTextStorage *_text;
  CutString *_string;
}

- (instancetype)initWithText:(NSTextStorage *)text {
  if ((self = [super init])) {
    _text = text;
    _string = [CutString new];
    _string.text = text.string;
    _string.cut = NSNotFound;
  }
  return self;
}

- (NSInteger)cut {
  return _string.cut;
}

- (void)setCut:(NSInteger)cut {
  _string.cut = cut;
}

- (NSString *)string {
  return _string;
}

- (NSDictionary *)attributesAtIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range {
  NSDictionary *attributes = [_text attributesAtIndex:index effectiveRange:range];
  if (!self.paragraphStyle) return attributes;
  NSMutableDictionary *changed = [attributes mutableCopy];
  changed[NSParagraphStyleAttributeName] = self.paragraphStyle;
  return changed;
}

- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string {
  [self doesNotRecognizeSelector:_cmd];
}

- (void)setAttributes:(NSDictionary *)attributes range:(NSRange)range {
  [self doesNotRecognizeSelector:_cmd];
}

@end
