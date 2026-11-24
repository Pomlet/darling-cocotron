#import "NSNibArchiveUnarchiver.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSNull.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>
#import <string.h>

@interface NSNibArchiveUnarchiver ()
- (id)objectAtIndex:(uint32_t)index;
- (NibArchiveValue *)valueForKey:(NSString *)key;
@end

@implementation NSNibArchiveUnarchiver

static uint32_t readU32(const uint8_t *bytes, NSUInteger length, NSUInteger offset)
{
    if (offset > length || length - offset < 4)
        [NSException raise:NSInvalidUnarchiveOperationException format:@"Truncated NIBArchive"];
    return (uint32_t)bytes[offset] | ((uint32_t)bytes[offset + 1] << 8) |
           ((uint32_t)bytes[offset + 2] << 16) | ((uint32_t)bytes[offset + 3] << 24);
}

static uint32_t readVar(const uint8_t *bytes, NSUInteger length, NSUInteger *offset)
{
    uint32_t result = 0;
    for (unsigned shift = 0; shift < 35; shift += 7) {
        if (*offset >= length)
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Truncated NIBArchive integer"];
        uint8_t byte = bytes[(*offset)++];
        result |= (uint32_t)(byte & 0x7f) << shift;
        if (byte & 0x80)
            return result;
    }
    [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid NIBArchive integer"];
    return 0;
}

static void requireBytes(NSUInteger length, NSUInteger offset, NSUInteger count)
{
    if (offset > length || count > length - offset)
        [NSException raise:NSInvalidUnarchiveOperationException format:@"Truncated NIBArchive value"];
}

- (instancetype)initForReadingWithData:(NSData *)data
{
    self = [super init];
    if (!self)
        return nil;
    _data = [data retain];
    _bytes = [_data bytes];
    _length = [_data length];
    if (_length < 50 || memcmp(_bytes, "NIBArchive", 10) != 0 ||
        readU32(_bytes, _length, 10) != 1)
        [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid NIBArchive header"];

    _objectCount = readU32(_bytes, _length, 18);
    uint32_t objectOffset = readU32(_bytes, _length, 22);
    uint32_t keyCount = readU32(_bytes, _length, 26);
    uint32_t keyOffset = readU32(_bytes, _length, 30);
    _valueCount = readU32(_bytes, _length, 34);
    uint32_t valueOffset = readU32(_bytes, _length, 38);
    uint32_t classCount = readU32(_bytes, _length, 42);
    uint32_t classOffset = readU32(_bytes, _length, 46);
    requireBytes(_length, objectOffset, 0);
    requireBytes(_length, keyOffset, 0);
    requireBytes(_length, valueOffset, 0);
    requireBytes(_length, classOffset, 0);
    if (_objectCount == 0 || _objectCount > _length || keyCount > _length ||
        _valueCount > _length || classCount > _length)
        [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid NIBArchive counts"];

    _objects = calloc(_objectCount, sizeof(*_objects));
    _values = calloc(_valueCount, sizeof(*_values));
    NSMutableArray *keys = [NSMutableArray arrayWithCapacity:keyCount];
    NSMutableArray *classes = [NSMutableArray arrayWithCapacity:classCount];
    NSUInteger offset = keyOffset;
    for (uint32_t i = 0; i < keyCount; ++i) {
        uint32_t size = readVar(_bytes, _length, &offset);
        requireBytes(_length, offset, size);
        NSString *key = [[[NSString alloc] initWithBytes:_bytes + offset length:size encoding:NSUTF8StringEncoding] autorelease];
        [keys addObject:key];
        offset += size;
    }
    _keys = [keys copy];

    offset = classOffset;
    for (uint32_t i = 0; i < classCount; ++i) {
        uint32_t size = readVar(_bytes, _length, &offset);
        uint32_t extra = readVar(_bytes, _length, &offset);
        requireBytes(_length, offset, (NSUInteger)extra * 4 + size);
        offset += (NSUInteger)extra * 4;
        NSUInteger nameSize = size && _bytes[offset + size - 1] == 0 ? size - 1 : size;
        NSString *name = [[[NSString alloc] initWithBytes:_bytes + offset length:nameSize encoding:NSUTF8StringEncoding] autorelease];
        [classes addObject:name];
        offset += size;
    }
    _classes = [classes copy];

    offset = objectOffset;
    for (uint32_t i = 0; i < _objectCount; ++i) {
        _objects[i].classIndex = readVar(_bytes, _length, &offset);
        _objects[i].firstValue = readVar(_bytes, _length, &offset);
        _objects[i].valueCount = readVar(_bytes, _length, &offset);
        if (_objects[i].classIndex >= classCount ||
            _objects[i].firstValue > _valueCount ||
            _objects[i].valueCount > _valueCount - _objects[i].firstValue)
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid NIBArchive object"];
    }

    offset = valueOffset;
    for (uint32_t i = 0; i < _valueCount; ++i) {
        NibArchiveValue *value = &_values[i];
        value->keyIndex = readVar(_bytes, _length, &offset);
        requireBytes(_length, offset, 1);
        value->type = _bytes[offset++];
        if (value->keyIndex >= keyCount)
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid NIBArchive key"];
        NSUInteger size = 0;
        switch (value->type) {
            case 0: case 1: case 2: case 3: size = 1u << value->type; break;
            case 4: case 5: case 9: break;
            case 6: case 10: size = 4; break;
            case 7: size = 8; break;
            case 8: size = readVar(_bytes, _length, &offset); break;
            default: [NSException raise:NSInvalidUnarchiveOperationException format:@"Unknown NIBArchive value type"];
        }
        requireBytes(_length, offset, size);
        if (value->type == 8)
            value->data = [[NSData alloc] initWithBytes:_bytes + offset length:size];
        else
            for (NSUInteger j = 0; j < size; ++j)
                value->bits |= (uint64_t)_bytes[offset + j] << (j * 8);
        offset += size;
    }

    _decoded = [[NSMutableArray alloc] initWithCapacity:_objectCount];
    for (uint32_t i = 0; i < _objectCount; ++i)
        [_decoded addObject:[NSNull null]];
    _classMap = [[NSMutableDictionary alloc] init];
    return self;
}

- (void)dealloc
{
    for (uint32_t i = 0; i < _valueCount; ++i)
        [_values[i].data release];
    free(_objects);
    free(_values);
    [_keys release];
    [_classes release];
    [_decoded release];
    [_classMap release];
    [_data release];
    [super dealloc];
}

- (BOOL)allowsKeyedCoding { return YES; }
- (void)setDelegate:(id)delegate { _delegate = delegate; }
- (id)delegate { return _delegate; }
- (void)finishDecoding { }
- (void)setClass:(Class)class forClassName:(NSString *)name
{
    [_classMap setObject:class forKey:name];
}

- (NibArchiveValue *)valueForKey:(NSString *)key
{
    NibArchiveObject object = _objects[_context];
    for (uint32_t i = 0; i < object.valueCount; ++i) {
        NibArchiveValue *value = &_values[object.firstValue + i];
        if ([_keys[value->keyIndex] isEqualToString:key])
            return value;
    }
    return NULL;
}

- (id)objectAtIndex:(uint32_t)index
{
    if (index >= _objectCount)
        [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid NIBArchive reference"];
    id cached = [_decoded objectAtIndex:index];
    if (cached != [NSNull null])
        return cached;
    NibArchiveObject object = _objects[index];
    NSString *className = _classes[object.classIndex];
    id result = nil;
    BOOL initializedWithCoder = NO;
    uint32_t previous = _context;
    _context = index;
    if ([className isEqualToString:@"NSString"]) {
        NibArchiveValue *bytes = [self valueForKey:@"NS.bytes"];
        result = [[[NSString alloc] initWithData:bytes->data encoding:NSUTF8StringEncoding] autorelease];
    } else if ([className isEqualToString:@"NSNumber"]) {
        result = [NSNumber numberWithLongLong:[self decodeInt64ForKey:@"NS.intval"]];
    } else if ([className isEqualToString:@"NSArray"] || [className isEqualToString:@"NSMutableArray"] ||
               [className isEqualToString:@"NSSet"] || [className isEqualToString:@"NSMutableSet"]) {
        NSMutableArray *items = [NSMutableArray array];
        for (uint32_t i = 0; i < object.valueCount; ++i) {
            NibArchiveValue *value = &_values[object.firstValue + i];
            if (value->type == 10 && [_keys[value->keyIndex] isEqualToString:@"UINibEncoderEmptyKey"])
                [items addObject:[self objectAtIndex:(uint32_t)value->bits]];
        }
        result = [className hasSuffix:@"Set"] ? [NSMutableSet setWithArray:items] : [NSMutableArray arrayWithArray:items];
    } else if ([className isEqualToString:@"NSDictionary"] || [className isEqualToString:@"NSMutableDictionary"]) {
        NSMutableDictionary *items = [NSMutableDictionary dictionary];
        [_decoded replaceObjectAtIndex:index withObject:items];
        id key = nil;
        for (uint32_t i = 0; i < object.valueCount; ++i) {
            NibArchiveValue *value = &_values[object.firstValue + i];
            if (![_keys[value->keyIndex] isEqualToString:@"UINibEncoderEmptyKey"])
                continue;
            if (value->type != 10)
                [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid NIBArchive dictionary entry"];
            id item = [self objectAtIndex:(uint32_t)value->bits];
            if (item == nil)
                [NSException raise:NSInvalidUnarchiveOperationException format:@"Null NIBArchive dictionary entry"];
            if (key == nil)
                key = item;
            else {
                [items setObject:item forKey:key];
                key = nil;
            }
        }
        if (key != nil)
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Unpaired NIBArchive dictionary key"];
        result = items;
    } else {
        Class class = [_classMap objectForKey:className];
        if (!class)
            class = NSClassFromString(className);
        if (!class)
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Unknown NIBArchive class %@", className];
        id allocated = [class alloc];
        [_decoded replaceObjectAtIndex:index withObject:allocated];
        result = [allocated initWithCoder:self];
        if ([result respondsToSelector:@selector(awakeAfterUsingCoder:)])
            result = [result awakeAfterUsingCoder:self];
        initializedWithCoder = YES;
    }
    _context = previous;
    if (!result)
        result = [NSNull null];
    [_decoded replaceObjectAtIndex:index withObject:result];
    if (initializedWithCoder && result != [NSNull null])
        [result release];
    if (result != [NSNull null] && [_delegate respondsToSelector:@selector(unarchiver:didDecodeObject:)])
        result = [_delegate unarchiver:(id)self didDecodeObject:result];
    return result == [NSNull null] ? nil : result;
}

- (id)decodeObjectForKey:(NSString *)key
{
    NibArchiveValue *value = [self valueForKey:key];
    if (!value || value->type == 9)
        return nil;
    if (value->type == 10)
        return [self objectAtIndex:(uint32_t)value->bits];
    if (value->type == 8)
        return value->data;
    return [NSNumber numberWithLongLong:[self decodeInt64ForKey:key]];
}

- (BOOL)containsValueForKey:(NSString *)key { return [self valueForKey:key] != NULL; }
- (int64_t)decodeInt64ForKey:(NSString *)key
{
    NibArchiveValue *value = [self valueForKey:key];
    if (!value) return 0;
    if (value->type == 4) return 1;
    if (value->type == 5 || value->type == 9) return 0;
    return (int64_t)value->bits;
}
- (int)decodeIntForKey:(NSString *)key { return (int)[self decodeInt64ForKey:key]; }
- (int32_t)decodeInt32ForKey:(NSString *)key { return (int32_t)[self decodeInt64ForKey:key]; }
- (NSInteger)decodeIntegerForKey:(NSString *)key { return (NSInteger)[self decodeInt64ForKey:key]; }
- (BOOL)decodeBoolForKey:(NSString *)key { return [self decodeInt64ForKey:key] != 0; }
- (float)decodeFloatForKey:(NSString *)key
{
    NibArchiveValue *value = [self valueForKey:key];
    if (!value) return 0;
    if (value->type == 6) {
        float result;
        memcpy(&result, &value->bits, sizeof(result));
        return result;
    }
    return (float)[self decodeDoubleForKey:key];
}
- (double)decodeDoubleForKey:(NSString *)key
{
    NibArchiveValue *value = [self valueForKey:key];
    if (!value) return 0;
    if (value->type == 7) {
        double result;
        memcpy(&result, &value->bits, sizeof(result));
        return result;
    }
    if (value->type == 6) {
        float result;
        memcpy(&result, &value->bits, sizeof(result));
        return result;
    }
    return (double)[self decodeInt64ForKey:key];
}
- (const uint8_t *)decodeBytesForKey:(NSString *)key returnedLength:(NSUInteger *)length
{
    NibArchiveValue *value = [self valueForKey:key];
    NSData *data = value && value->type == 8 ? value->data : nil;
    if (length) *length = [data length];
    return [data bytes];
}

- (void)replaceObject:(id)oldObject withObject:(id)newObject
{
    if ([_delegate respondsToSelector:@selector(unarchiver:willReplaceObject:withObject:)])
        [_delegate unarchiver:(id)self willReplaceObject:oldObject withObject:newObject];
    for (uint32_t i = 0; i < _objectCount; ++i)
        if ([_decoded objectAtIndex:i] == oldObject)
            [_decoded replaceObjectAtIndex:i withObject:newObject];
}
@end
