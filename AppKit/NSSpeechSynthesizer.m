/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSSpeechSynthesizer.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSValue.h>
#import <dispatch/dispatch.h>

NSVoiceGenderName const NSVoiceGenderFemale = @"VoiceGenderFemale";
NSVoiceGenderName const NSVoiceGenderMale = @"VoiceGenderMale";

NSVoiceAttributeKey const NSVoiceName = @"VoiceName";
NSVoiceAttributeKey const NSVoiceIdentifier = @"VoiceIdentifier";
NSVoiceAttributeKey const NSVoiceGender = @"VoiceGender";
NSVoiceAttributeKey const NSVoiceDemoText = @"VoiceDemoText";
NSVoiceAttributeKey const NSVoiceLocaleIdentifier = @"VoiceLocaleIdentifier";

NSSpeechPropertyKey const NSSpeechRateProperty = @"rate";
NSSpeechPropertyKey const NSSpeechPitchBaseProperty = @"pbas";
NSSpeechPropertyKey const NSSpeechVolumeProperty = @"volm";
NSSpeechPropertyKey const NSSpeechCharacterModeProperty = @"char";
NSSpeechPropertyKey const NSSpeechStatusProperty = @"stat";
NSString * const NSSpeechStatusOutputPaused = @"OutputPaused";
NSString * const NSSpeechModeLiteral = @"LTRL";
NSString * const NSSpeechModeNormal = @"NORM";

// There is no speech engine. The synthesizer offers one voice, the system default, and an
// utterance starts and finishes at once (on the main queue), as AVSpeechSynthesizer does here.
static NSString * const defaultVoiceIdentifier = @"com.apple.speech.synthesis.voice.Alex";

@implementation NSSpeechSynthesizer

+ (NSArray<NSSpeechSynthesizerVoiceName> *) availableVoices {
    return [NSArray arrayWithObject: defaultVoiceIdentifier];
}

+ (NSSpeechSynthesizerVoiceName) defaultVoice {
    return defaultVoiceIdentifier;
}

+ (NSDictionary<NSVoiceAttributeKey, id> *) attributesForVoice: (NSSpeechSynthesizerVoiceName) voice {
    if (![voice isEqualToString: defaultVoiceIdentifier])
        return nil;
    return [NSDictionary dictionaryWithObjectsAndKeys:
        defaultVoiceIdentifier, NSVoiceIdentifier,
        @"Alex", NSVoiceName,
        @"en_US", NSVoiceLocaleIdentifier,
        NSVoiceGenderMale, NSVoiceGender,
        @"Most people recognize me by my voice.", NSVoiceDemoText,
        nil];
}

+ (BOOL) isAnyApplicationSpeaking {
    return NO;
}

- (instancetype) init {
    return [self initWithVoice: nil];
}

- (instancetype) initWithVoice: (NSSpeechSynthesizerVoiceName) voice {
    self = [super init];
    if (self == nil)
        return nil;
    if (![self setVoice: voice]) {
        [self release];
        return nil;
    }
    NS_EXTRA(NSSpeechSynthesizer, self)->_rate = 175;
    NS_EXTRA(NSSpeechSynthesizer, self)->_volume = 1;
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSpeechSynthesizer, self))
        [NS_EXTRA(NSSpeechSynthesizer, self)->_voice release];
    NS_EXTRA_FREE(NSSpeechSynthesizer, self);
    [super dealloc];
}

- (id<NSSpeechSynthesizerDelegate>) delegate {
    return NS_EXTRA(NSSpeechSynthesizer, self)->_delegate;
}

- (void) setDelegate: (id<NSSpeechSynthesizerDelegate>) delegate {
    NS_EXTRA(NSSpeechSynthesizer, self)->_delegate = delegate;
}

- (BOOL) isSpeaking {
    return NS_EXTRA(NSSpeechSynthesizer, self)->_speaking;
}

- (float) rate {
    return NS_EXTRA(NSSpeechSynthesizer, self)->_rate;
}

- (void) setRate: (float) rate {
    NS_EXTRA(NSSpeechSynthesizer, self)->_rate = rate;
}

- (float) volume {
    return NS_EXTRA(NSSpeechSynthesizer, self)->_volume;
}

- (void) setVolume: (float) volume {
    NS_EXTRA(NSSpeechSynthesizer, self)->_volume = volume < 0 ? 0 : volume > 1 ? 1 : volume;
}

- (BOOL) usesFeedbackWindow {
    return NS_EXTRA(NSSpeechSynthesizer, self)->_usesFeedbackWindow;
}

- (void) setUsesFeedbackWindow: (BOOL) usesFeedbackWindow {
    NS_EXTRA(NSSpeechSynthesizer, self)->_usesFeedbackWindow = usesFeedbackWindow;
}

- (NSSpeechSynthesizerVoiceName) voice {
    return NS_EXTRA(NSSpeechSynthesizer, self)->_voice;
}

// A nil voice selects the default voice.
- (BOOL) setVoice: (NSSpeechSynthesizerVoiceName) voice {
    if (voice == nil)
        voice = [NSSpeechSynthesizer defaultVoice];
    if ([NSSpeechSynthesizer attributesForVoice: voice] == nil)
        return NO;

    NSString *old = NS_EXTRA(NSSpeechSynthesizer, self)->_voice;
    NS_EXTRA(NSSpeechSynthesizer, self)->_voice = [voice copy];
    [old release];
    return YES;
}

// Ends the current utterance on the main queue unless it was stopped, paused or replaced first.
- (void) _scheduleFinish {
    NSUInteger generation = NS_EXTRA(NSSpeechSynthesizer, self)->_generation;
    [self retain];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (NS_EXTRA(NSSpeechSynthesizer, self)->_generation == generation &&
            NS_EXTRA(NSSpeechSynthesizer, self)->_speaking && !NS_EXTRA(NSSpeechSynthesizer, self)->_paused)
            [self _finish: YES];
        [self release];
    });
}

- (void) _finish: (BOOL) finishedSpeaking {
    NS_EXTRA(NSSpeechSynthesizer, self)->_speaking = NO;
    NS_EXTRA(NSSpeechSynthesizer, self)->_paused = NO;
    NS_EXTRA(NSSpeechSynthesizer, self)->_generation++;

    id delegate = NS_EXTRA(NSSpeechSynthesizer, self)->_delegate;
    if ([delegate respondsToSelector: @selector(speechSynthesizer:didFinishSpeaking:)])
        [delegate speechSynthesizer: self didFinishSpeaking: finishedSpeaking];
}

// Speaking a new string stops the current one first.
- (BOOL) startSpeakingString: (NSString *) string {
    if (NS_EXTRA(NSSpeechSynthesizer, self)->_speaking)
        [self _finish: NO];
    NS_EXTRA(NSSpeechSynthesizer, self)->_speaking = YES;
    [self _scheduleFinish];
    return YES;
}

// Without an engine there is no audio to write.
- (BOOL) startSpeakingString: (NSString *) string toURL: (NSURL *) url {
    return NO;
}

- (void) stopSpeaking {
    [self stopSpeakingAtBoundary: NSSpeechImmediateBoundary];
}

- (void) stopSpeakingAtBoundary: (NSSpeechBoundary) boundary {
    if (NS_EXTRA(NSSpeechSynthesizer, self)->_speaking)
        [self _finish: NO];
}

- (void) pauseSpeakingAtBoundary: (NSSpeechBoundary) boundary {
    if (NS_EXTRA(NSSpeechSynthesizer, self)->_speaking)
        NS_EXTRA(NSSpeechSynthesizer, self)->_paused = YES;
}

- (void) continueSpeaking {
    if (!NS_EXTRA(NSSpeechSynthesizer, self)->_paused)
        return;
    NS_EXTRA(NSSpeechSynthesizer, self)->_paused = NO;
    [self _scheduleFinish];
}

- (void) addSpeechDictionary: (NSDictionary<NSString *, id> *) speechDictionary {
}

- (NSString *) phonemesFromText: (NSString *) text {
    return @"";
}

- (id) objectForProperty: (NSSpeechPropertyKey) property error: (NSError **) error {
    if ([property isEqualToString: NSSpeechRateProperty])
        return [NSNumber numberWithFloat: [self rate]];
    if ([property isEqualToString: NSSpeechVolumeProperty])
        return [NSNumber numberWithFloat: [self volume]];
    if ([property isEqualToString: NSSpeechStatusProperty])
        return [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithBool: [self isSpeaking]], @"OutputBusy",
            [NSNumber numberWithBool: NS_EXTRA(NSSpeechSynthesizer, self)->_paused], NSSpeechStatusOutputPaused,
            nil];
    if (error != NULL)
        *error = [NSError errorWithDomain: NSOSStatusErrorDomain code: -50 userInfo: nil];
    return nil;
}

- (BOOL) setObject: (id) object forProperty: (NSSpeechPropertyKey) property error: (NSError **) error {
    if ([property isEqualToString: NSSpeechRateProperty]) {
        [self setRate: [object floatValue]];
        return YES;
    }
    if ([property isEqualToString: NSSpeechVolumeProperty]) {
        [self setVolume: [object floatValue]];
        return YES;
    }
    if (error != NULL)
        *error = [NSError errorWithDomain: NSOSStatusErrorDomain code: -50 userInfo: nil];
    return NO;
}

@end
