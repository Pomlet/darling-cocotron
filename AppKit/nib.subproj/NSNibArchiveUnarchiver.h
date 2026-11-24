#import <Foundation/NSCoder.h>

@class NSData, NSString, NSArray, NSMutableArray, NSMutableDictionary;

typedef struct {
    uint32_t classIndex, firstValue, valueCount;
} NibArchiveObject;

typedef struct {
    uint32_t keyIndex;
    uint8_t type;
    uint64_t bits;
    NSData *data;
} NibArchiveValue;

@interface NSNibArchiveUnarchiver : NSCoder {
    NSData *_data;
    const uint8_t *_bytes;
    NSUInteger _length;
    NibArchiveObject *_objects;
    NibArchiveValue *_values;
    NSArray *_keys;
    NSArray *_classes;
    NSMutableArray *_decoded;
    NSMutableDictionary *_classMap;
    uint32_t _objectCount, _valueCount, _context;
    id _delegate;
}
- (instancetype)initForReadingWithData:(NSData *)data;
- (void)setDelegate:(id)delegate;
- (id)delegate;
- (void)setClass:(Class)class forClassName:(NSString *)name;
- (void)replaceObject:(id)oldObject withObject:(id)newObject;
- (void)finishDecoding;
@end
