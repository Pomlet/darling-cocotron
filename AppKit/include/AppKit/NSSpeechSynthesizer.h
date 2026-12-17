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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>

typedef NSString *NSVoiceGenderName NS_STRING_ENUM;

APPKIT_EXPORT NSVoiceGenderName const NSVoiceGenderFemale;
APPKIT_EXPORT NSVoiceGenderName const NSVoiceGenderMale;

typedef NSString *NSVoiceAttributeKey NS_STRING_ENUM;

APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceName;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceIdentifier;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceGender;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceDemoText;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceLocaleIdentifier;

typedef NSString *NSSpeechPropertyKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechRateProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechPitchBaseProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechVolumeProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechCharacterModeProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechStatusProperty;
APPKIT_EXPORT NSString *const NSSpeechStatusOutputPaused;
APPKIT_EXPORT NSString *const NSSpeechModeLiteral;
APPKIT_EXPORT NSString *const NSSpeechModeNormal;

typedef NSString *NSSpeechSynthesizerVoiceName NS_STRING_ENUM;

typedef NS_ENUM(NSUInteger, NSSpeechBoundary) {
    NSSpeechImmediateBoundary = 0,
    NSSpeechWordBoundary,
    NSSpeechSentenceBoundary
};

@class NSArray, NSDictionary, NSError, NSURL;
@protocol NSSpeechSynthesizerDelegate;

// Legacy ABI instance size: Apple's 8 bytes, one private pointer (see AppKitIvarLayout.h).
@interface NSSpeechSynthesizer : NSObject {
    NS_EXTRA_IVARS_BEGIN(NSSpeechSynthesizer)
        NSSpeechSynthesizerVoiceName _voice;
        id _delegate;
        float _rate;
        float _volume;
        BOOL _speaking;
        BOOL _paused;
        BOOL _usesFeedbackWindow;
        NSUInteger _generation;
    NS_EXTRA_IVARS_END(NSSpeechSynthesizer)
}

+ (NSArray<NSSpeechSynthesizerVoiceName> *) availableVoices;
+ (NSSpeechSynthesizerVoiceName) defaultVoice;
+ (NSDictionary<NSVoiceAttributeKey, id> *) attributesForVoice: (NSSpeechSynthesizerVoiceName) voice;
+ (BOOL) isAnyApplicationSpeaking;

- (instancetype) initWithVoice: (NSSpeechSynthesizerVoiceName) voice;

@property(assign) id<NSSpeechSynthesizerDelegate> delegate;
@property(readonly, getter=isSpeaking) BOOL speaking;
@property float rate;
@property float volume;
@property BOOL usesFeedbackWindow;

- (NSSpeechSynthesizerVoiceName) voice;
- (BOOL) setVoice: (NSSpeechSynthesizerVoiceName) voice;

- (BOOL) startSpeakingString: (NSString *) string;
- (BOOL) startSpeakingString: (NSString *) string toURL: (NSURL *) url;
- (void) stopSpeaking;
- (void) stopSpeakingAtBoundary: (NSSpeechBoundary) boundary;
- (void) pauseSpeakingAtBoundary: (NSSpeechBoundary) boundary;
- (void) continueSpeaking;

- (void) addSpeechDictionary: (NSDictionary<NSString *, id> *) speechDictionary;
- (NSString *) phonemesFromText: (NSString *) text;
- (id) objectForProperty: (NSSpeechPropertyKey) property error: (NSError **) error;
- (BOOL) setObject: (id) object forProperty: (NSSpeechPropertyKey) property error: (NSError **) error;
@end

@protocol NSSpeechSynthesizerDelegate <NSObject>
@optional
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didFinishSpeaking: (BOOL) finishedSpeaking;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender willSpeakWord: (NSRange) characterRange ofString: (NSString *) string;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender willSpeakPhoneme: (short) phonemeOpcode;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didEncounterErrorAtIndex: (NSUInteger) characterIndex
                  ofString: (NSString *) string message: (NSString *) message;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didEncounterSyncMessage: (NSString *) message;
@end
