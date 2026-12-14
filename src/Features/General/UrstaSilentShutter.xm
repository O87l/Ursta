#import "SPKStrings.h"
#import "../../Utils.h"

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <substrate.h>

#include "../../../modules/SPKSideloadFix/fishhook/fishhook.h"

// Silent camera shutter.
//
// Instagram does not play the shutter click itself on the main camera path:
// AVFoundation plays the system photo-shutter sound (SystemSoundID 1108,
// photoShutter.caf) when a photo capture begins. There is no public API to
// opt out, and in some regions iOS forces the sound regardless of the
// silent switch. The in-process levers that exist, all used here and all
// gated on the pref at call time:
//
//  1. Dispose SystemSoundID 1108 right before a photo capture starts (and
//     again as it finishes starting). Disposing the ID the system is about
//     to play is the long-standing silent-shutter technique; the system
//     re-creates it for the next capture, so this must run per capture.
//  2. Fishhook AudioServicesPlaySystemSound / PlayAlertSound (and the
//     WithCompletion variant) to drop an explicit 1108 play from any
//     in-process caller.
//  3. Drop AVAudioPlayer playback of a shutter-named sound file, for
//     camera surfaces that play their own click.
//
// Honest limit: if a future iOS moves the click fully out of process and
// stops honouring the disposed ID, this becomes a no-op rather than a
// crash — every path falls through to the original behaviour.

static NSString *const kUrstaSilentShutterKey = @"ursta_silent_shutter";

// System photo-shutter sound. Undocumented but stable since iOS 7
// (photoShutter.caf); the only ID this feature touches.
static SystemSoundID const kUrstaShutterSoundID = 1108;

static BOOL UrstaSilentShutterEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaSilentShutterKey];
}

static void UrstaDisposeShutterSound(void) {
    if (UrstaSilentShutterEnabled())
        AudioServicesDisposeSystemSoundID(kUrstaShutterSoundID);
}

#pragma mark - AudioServices fishhooks

static void (*orig_AudioServicesPlaySystemSound)(SystemSoundID) = AudioServicesPlaySystemSound;
static void UrstaAudioServicesPlaySystemSound(SystemSoundID soundID) {
    if (soundID == kUrstaShutterSoundID && UrstaSilentShutterEnabled())
        return;
    orig_AudioServicesPlaySystemSound(soundID);
}

static void (*orig_AudioServicesPlayAlertSound)(SystemSoundID) = AudioServicesPlayAlertSound;
static void UrstaAudioServicesPlayAlertSound(SystemSoundID soundID) {
    if (soundID == kUrstaShutterSoundID && UrstaSilentShutterEnabled())
        return;
    orig_AudioServicesPlayAlertSound(soundID);
}

static void (*orig_AudioServicesPlaySystemSoundWithCompletion)(SystemSoundID, void (^)(void)) = AudioServicesPlaySystemSoundWithCompletion;
static void UrstaAudioServicesPlaySystemSoundWithCompletion(SystemSoundID soundID, void (^completion)(void)) {
    if (soundID == kUrstaShutterSoundID && UrstaSilentShutterEnabled()) {
        // Callers may chain capture work off the completion; never drop it.
        if (completion)
            completion();
        return;
    }
    orig_AudioServicesPlaySystemSoundWithCompletion(soundID, completion);
}

#pragma mark - Capture hooks

%group UrstaSilentShutterHooks

%hook AVCapturePhotoOutput
- (void)capturePhotoWithSettings:(AVCapturePhotoSettings *)settings
                        delegate:(id<AVCapturePhotoCaptureDelegate>)delegate {
    UrstaDisposeShutterSound();
    %orig;
    // The click is scheduled as capture begins; disposing again right after
    // covers builds where the ID is (re)created during capture setup.
    UrstaDisposeShutterSound();
}
%end

%hook AVAudioPlayer
- (BOOL)play {
    if (UrstaSilentShutterEnabled()) {
        NSString *fileName = self.url.lastPathComponent.lowercaseString;
        if ([fileName containsString:@"shutter"] || [fileName containsString:@"photoshutter"] ||
            [fileName containsString:@"camera_click"] || [fileName containsString:@"cameraclick"]) {
            SPKLog(@"General", @"[Ursta] Silent shutter: dropped AVAudioPlayer click %@", fileName);
            return YES;
        }
    }
    return %orig;
}
%end

%end

extern "C" void SPKInstallUrstaSilentShutterHooksIfEnabled(void) {
    if (!UrstaSilentShutterEnabled())
        return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaSilentShutterHooks);

        int result = rebind_symbols((struct rebinding[]){
                                        {"AudioServicesPlaySystemSound",
                                         (void *)UrstaAudioServicesPlaySystemSound,
                                         (void **)&orig_AudioServicesPlaySystemSound},
                                        {"AudioServicesPlayAlertSound",
                                         (void *)UrstaAudioServicesPlayAlertSound,
                                         (void **)&orig_AudioServicesPlayAlertSound},
                                        {"AudioServicesPlaySystemSoundWithCompletion",
                                         (void *)UrstaAudioServicesPlaySystemSoundWithCompletion,
                                         (void **)&orig_AudioServicesPlaySystemSoundWithCompletion},
                                    },
                                    3);
        SPKLog(@"General", @"[Ursta] Silent shutter installed (fishhook result=%d)", result);
    });
}
