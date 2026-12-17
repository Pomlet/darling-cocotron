// Copyright (C) 2026 Lubos Dolezel
//
// NSSpeechSynthesizer offers a default voice that is among the available voices and has
// attributes, so a synthesizer created with nil or that voice uses it, and an unknown voice is
// refused. Speaking a string makes the synthesizer busy and later tells the delegate it finished;
// stopping tells the delegate it did not.
// Build: clang -framework AppKit appkit-speech-synthesizer.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Recorder : NSObject <NSSpeechSynthesizerDelegate>
@property(retain) NSMutableArray *finished;
@end
@implementation Recorder
- (void)speechSynthesizer:(NSSpeechSynthesizer *)sender didFinishSpeaking:(BOOL)finishedSpeaking {
    [self.finished addObject:@(finishedSpeaking)];
}
@end

static void drain(void) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *voice = [NSSpeechSynthesizer defaultVoice];
        CHECK(voice != nil);
        CHECK([[NSSpeechSynthesizer availableVoices] containsObject:voice]);
        NSDictionary *attributes = [NSSpeechSynthesizer attributesForVoice:voice];
        CHECK([attributes[NSVoiceIdentifier] isEqual:voice]);
        CHECK(attributes[NSVoiceName] != nil && attributes[NSVoiceLocaleIdentifier] != nil);
        CHECK([NSSpeechSynthesizer attributesForVoice:@"no.such.voice"] == nil);

        NSSpeechSynthesizer *synth = [[NSSpeechSynthesizer alloc] initWithVoice:nil];
        CHECK([[synth voice] isEqual:voice]);
        CHECK([[[NSSpeechSynthesizer alloc] initWithVoice:voice] voice] != nil);
        CHECK([[NSSpeechSynthesizer alloc] initWithVoice:@"no.such.voice"] == nil);
        CHECK(![synth setVoice:@"no.such.voice"] && [[synth voice] isEqual:voice]);

        Recorder *recorder = [Recorder new];
        recorder.finished = [NSMutableArray array];
        synth.delegate = recorder;
        CHECK([synth startSpeakingString:@"Hello."]);
        CHECK(synth.isSpeaking);
        drain();
        CHECK(!synth.isSpeaking);
        CHECK([recorder.finished isEqual:@[ @YES ]]);

        [synth startSpeakingString:@"Again."];
        [synth stopSpeaking];
        drain();
        CHECK(!synth.isSpeaking);
        CHECK([recorder.finished isEqual:(@[ @YES, @NO ])]);

        synth.rate = 200;
        NSError *error = nil;
        CHECK([[synth objectForProperty:NSSpeechRateProperty error:&error] floatValue] == 200);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
