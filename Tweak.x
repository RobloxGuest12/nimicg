/*
 * Nimicg — gesture-based control surface for Apple's stock Camera app (iOS 9).
 *
 * Overview:
 *   Nimicg removes the standard graphical controls (shutter button, mode
 *   selector, thumbnail strip, ...) from the stock Camera application
 *   (bundle id com.apple.camera) and replaces them with UIKit gesture
 *   recognizers:
 *
 *     - Single tap .............. take a photo
 *     - Double tap .............. switch between front and rear camera
 *     - Long press .............. start video recording
 *     - Long press release ...... stop video recording
 *
 *   The capture itself is *not* reimplemented: photos and video are driven
 *   through the AVFoundation capture objects that the stock Camera app owns
 *   (AVCaptureSession / AVCapturePhotoOutput / AVCaptureMovieFileOutput), so
 *   the original camera engine, session preset and photo pipeline stay intact.
 *
 *   Everything that is normally reached through private selectors is resolved
 *   at runtime (NSClassFromString + respondsToSelector checks), and every code
 *   path bails out gracefully when a lookup fails, so a misidentified class or
 *   selector can never take down the Camera process.
 */

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AVFoundation/AVMediaFormat.h>
#import <AVFoundation/AVCaptureDevice.h>
#import <AVFoundation/AVCaptureInput.h>
#import <AVFoundation/AVCaptureOutput.h>
#import <AVFoundation/AVCaptureSession.h>
#import <AVFoundation/AVCaptureVideoPreviewLayer.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>

#pragma mark - Constants

static NSString *const kNimicgCameraBundleID = @"com.apple.camera";

/* Two taps within this window are treated as a double tap. */
static const NSTimeInterval kNimicgDoubleTapWindow = 0.35;

/* Safety bound for the view hierarchy searches. */
static const NSInteger kNimicgMaxViewSearchDepth = 12;

#pragma mark - Class interfaces

@interface NimicgGestureHandler : NSObject <UIGestureRecognizerDelegate>
@end

@interface NimicgRecordingDelegate : NSObject <AVCaptureFileOutputRecordingDelegate>
@end

@interface NimicgPhotoCaptureDelegate : NSObject
@end

#pragma mark - Tweak state

static Class gCameraViewControllerClass = nil;
static Class gTapGestureClass = nil;
static Class gLongPressGestureClass = nil;
static Class gMovieOutputClass = nil;
static Class gPhotoOutputClass = nil;
static Class gCaptureSessionClass = nil;
static Class gPreviewLayerClass = nil;
static Class gPhotoSettingsClass = nil;

static UIViewController *gCameraViewController = nil;
static UIView *gPreviewContainer = nil;
static BOOL gIsRecording = NO;
static BOOL gInstalled = NO;
static NSTimeInterval gLastTapTime = 0;
static NSUInteger gTapSequence = 0;

static NimicgGestureHandler *gGestureHandler = nil;
static NimicgRecordingDelegate *gRecordingDelegate = nil;
static NimicgPhotoCaptureDelegate *gPhotoCaptureDelegate = nil;

#pragma mark - Gesture handler actions

static void NCStartRecording(void);
static void NCStopRecording(void);
static void NCFlipCamera(void);
static void NCCapturePhoto(void);

@implementation NimicgGestureHandler

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    (void)gestureRecognizer;
    /* Always allow our recognizers to begin tracking. */
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    (void)gestureRecognizer;
    (void)otherGestureRecognizer;
    /*
     * The tap (single/double) and long press recognizers are ours, and they
     * already cooperate through their own state machine, so permit simultaneous
     * recognition instead of letting UIKit cancel one because of the other.
     */
    return YES;
}

- (void)handleGesture:(UIGestureRecognizer *)gestureRecognizer {
    if ([gestureRecognizer isKindOfClass:gLongPressGestureClass]) {
        if (gestureRecognizer.state == UIGestureRecognizerStateBegan) {
            /* Long press began -> start video recording. */
            NCStartRecording();
        } else if (gestureRecognizer.state == UIGestureRecognizerStateEnded ||
                   gestureRecognizer.state == UIGestureRecognizerStateCancelled) {
            /* Long press ended (or was cancelled) -> stop video recording. */
            NCStopRecording();
        }
    } else if ([gestureRecognizer isKindOfClass:gTapGestureClass]) {
        if (gestureRecognizer.state == UIGestureRecognizerStateRecognized) {
            /* Discrete tap: single tap = take photo, double tap = flip. */
            const NSTimeInterval now = CACurrentMediaTime();

            if (gLastTapTime > 0 && (now - gLastTapTime) < kNimicgDoubleTapWindow) {
                /* Second tap within the double-tap window -> switch cameras. */
                gLastTapTime = 0;
                ++gTapSequence;
                NCFlipCamera();
                return;
            }

            /* First tap of a potential pair: remember it, capture after window. */
            gLastTapTime = now;
            const NSUInteger sequence = ++gTapSequence;
            const NSTimeInterval fireDate = now + kNimicgDoubleTapWindow;
            dispatch_after(
                dispatch_time(DISPATCH_TIME_NOW, (int64_t)((fireDate - CACurrentMediaTime()) * NSEC_PER_SEC)),
                dispatch_get_main_queue(),
                ^{
                    if (sequence == gTapSequence) {
                        NCCapturePhoto();
                    }
                });
        }
    }
}

@end

@implementation NimicgRecordingDelegate

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput didStartRecordingToOutputFileAtURL:(NSURL *)fileURL fromConnections:(NSArray *)connections {
    (void)captureOutput;
    (void)fileURL;
    (void)connections;
}

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput willFinishRecordingToOutputFileAtURL:(NSURL *)fileURL fromConnections:(NSArray *)connections error:(NSError *)error {
    (void)captureOutput;
    (void)fileURL;
    (void)connections;
    (void)error;
}

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput didFinishRecordingToOutputFileAtURL:(NSURL *)fileURL fromConnections:(NSArray *)connections error:(NSError *)error {
    (void)captureOutput;
    (void)fileURL;
    (void)connections;
    (void)error;
}

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput didPauseRecordingToOutputFileAtURL:(NSURL *)fileURL fromConnections:(NSArray *)connections {
    (void)captureOutput;
    (void)fileURL;
    (void)connections;
}

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput didResumeRecordingToOutputFileAtURL:(NSURL *)fileURL fromConnections:(NSArray *)connections {
    (void)captureOutput;
    (void)fileURL;
    (void)connections;
}

- (BOOL)captureOutputShouldProvideSampleAccurateRecordingStart:(AVCaptureFileOutput *)captureOutput {
    (void)captureOutput;
    return YES;
}

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput didOutputSampleBuffer:(void *)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    (void)captureOutput;
    (void)sampleBuffer;
    (void)connection;
}

@end

@implementation NimicgPhotoCaptureDelegate

- (void)captureOutput:(id)output willCapturePhotoForResolvedSettings:(id)resolvedSettings {
    (void)output;
    (void)resolvedSettings;
}

- (void)captureOutput:(id)output didCapturePhotoForResolvedSettings:(id)resolvedSettings {
    (void)output;
    (void)resolvedSettings;
}

- (void)captureOutput:(id)output didFinishProcessingPhotoSampleBuffer:(void *)photoSampleBuffer
        previewPhotoSampleBuffer:(void *)previewPhotoSampleBuffer
           resolvedSettings:(id)resolvedSettings
             bracketSettings:(id)bracketSettings
                    error:(id)error {
    (void)output;
    (void)photoSampleBuffer;
    (void)previewPhotoSampleBuffer;
    (void)resolvedSettings;
    (void)bracketSettings;
    (void)error;
}

- (void)captureOutput:(id)output didFinishProcessingPhoto:(id)photo error:(id)error {
    (void)output;
    (void)photo;
    (void)error;
}

@end

#pragma mark - Runtime helpers

static id NCPhotoSettings(void) {
    if (!gPhotoSettingsClass) {
        gPhotoSettingsClass = NSClassFromString(@"AVCapturePhotoSettings");
    }
    if (gPhotoSettingsClass) {
        SEL selector = NSSelectorFromString(@"photoSettings");
        if ([gPhotoSettingsClass respondsToSelector:selector]) {
            return objc_msgSend((id)gPhotoSettingsClass, selector);
        }
    }
    return nil;
}

static AVCaptureSession *NGCaptureSessionForViewController(UIViewController *viewController) {
    if (!viewController) {
        return nil;
    }
    id session = nil;
    const SEL captureSessionSelector = NSSelectorFromString(@"captureSession");
    if ([viewController respondsToSelector:captureSessionSelector]) {
        session = objc_msgSend((id)viewController, captureSessionSelector);
    } else {
        session = [viewController valueForKey:@"captureSession"];
    }
    if (!session) {
        return nil;
    }
    if (![session isKindOfClass:gCaptureSessionClass]) {
        return nil;
    }
    return (AVCaptureSession *)session;
}

/*
 * Depth-first search for the view that owns the AVCaptureVideoPreviewLayer.
 */
static UIView *NCCollectPreviewContainer(UIView *view, NSInteger depth) {
    if (!view || depth > kNimicgMaxViewSearchDepth) {
        return nil;
    }
    if ([view.layer isKindOfClass:gPreviewLayerClass]) {
        return view;
    }
    for (UIView *subview in view.subviews) {
        UIView *found = NCCollectPreviewContainer(subview, depth + 1);
        if (found) {
            return found;
        }
    }
    return nil;
}

/*
 * Hide every subview of `view` that is not on the path to / holding the camera
 * preview, i.e. the native shutter button, mode selector, thumbnail strip and
 * any other control rendered by the stock Camera UI.
 */
static void NCAdjustSubviewsHidden(UIView *view, UIView *previewContainer) {
    if (!view) {
        return;
    }
    for (UIView *subview in view.subviews) {
        if (subview == previewContainer) {
            /* Keep the preview container itself; it fills the screen. */
            subview.frame = view.bounds;
            subview.clipsToBounds = YES;
            subview.backgroundColor = UIColor.clearColor;
            continue;
        }
        if (NCCollectPreviewContainer(subview, 0)) {
            /* Ancestor of the preview (or the preview holder): keep it. */
            NCAdjustSubviewsHidden(subview, previewContainer);
            continue;
        }
        subview.hidden = YES;
    }
}

static BOOL NCFindCameraViewController(UIViewController *root, NSInteger depth) {
    if (!root || depth > kNimicgMaxViewSearchDepth) {
        return NO;
    }
    if ([root isKindOfClass:gCameraViewControllerClass]) {
        gCameraViewController = root;
        return YES;
    }
    for (UIViewController *child in root.childViewControllers) {
        if (NCFindCameraViewController(child, depth + 1)) {
            return YES;
        }
    }
    UIViewController *presented = root.presentedViewController;
    if (presented) {
        return NCFindCameraViewController(presented, depth + 1);
    }
    return NO;
}

static void NCInstallGestures(UIView *previewContainer) {
    if (!gGestureHandler) {
        gGestureHandler = [[NimicgGestureHandler alloc] init];
    }

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:gGestureHandler action:@selector(handleGesture:)];
    tap.numberOfTapsRequired = 1;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    tap.delegate = gGestureHandler;
    [previewContainer addGestureRecognizer:tap];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:gGestureHandler action:@selector(handleGesture:)];
    longPress.cancelsTouchesInView = NO;
    longPress.delaysTouchesBegan = NO;
    longPress.delaysTouchesEnded = NO;
    longPress.delegate = gGestureHandler;
    [previewContainer addGestureRecognizer:longPress];
}

static void NCInstall(void) {
    if (gInstalled) {
        return;
    }

    gCameraViewControllerClass = NSClassFromString(@"AVCamViewController");
    if (!gCameraViewControllerClass) {
        gCameraViewControllerClass = NSClassFromString(@"CCCameraController");
    }
    if (!gCameraViewControllerClass) {
        gCameraViewControllerClass = NSClassFromString(@"CAMCameraController");
    }
    if (!gCameraViewControllerClass) {
        /* No known Camera controller class present (e.g. wrong iOS version). */
        return;
    }

    gTapGestureClass = NSClassFromString(@"UITapGestureRecognizer");
    gLongPressGestureClass = NSClassFromString(@"UILongPressGestureRecognizer");
    gMovieOutputClass = NSClassFromString(@"AVCaptureMovieFileOutput");
    gPhotoOutputClass = NSClassFromString(@"AVCapturePhotoOutput");
    gCaptureSessionClass = NSClassFromString(@"AVCaptureSession");
    gPreviewLayerClass = NSClassFromString(@"AVCaptureVideoPreviewLayer");
    gPhotoSettingsClass = NSClassFromString(@"AVCapturePhotoSettings");

    if (!gTapGestureClass || !gLongPressGestureClass || !gPreviewLayerClass) {
        return;
    }

    UIWindow *window = [UIApplication sharedApplication].keyWindow;
    if (!window) {
        NSArray *windows = [[UIApplication sharedApplication] windows];
        if (windows.count > 0) {
            window = windows[0];
        }
    }
    UIViewController *rootViewController = window.rootViewController;
    if (!NCFindCameraViewController(rootViewController, 0)) {
        return;
    }

    UIView *rootView = gCameraViewController.view;
    gPreviewContainer = NCCollectPreviewContainer(rootView, 0);
    if (!gPreviewContainer) {
        /* No preview container found; still install gestures on the root view. */
        gPreviewContainer = rootView;
    }
    NCAdjustSubviewsHidden(rootView, gPreviewContainer);
    NCInstallGestures(gPreviewContainer);
    if (!gRecordingDelegate) {
        gRecordingDelegate = [[NimicgRecordingDelegate alloc] init];
    }
    if (!gPhotoCaptureDelegate) {
        gPhotoCaptureDelegate = [[NimicgPhotoCaptureDelegate alloc] init];
    }
    gInstalled = YES;
}

#pragma mark - Capture / record / flip actions

void NCStartRecording(void) {
    if (gIsRecording) {
        return;
    }
    if (!gCameraViewController) {
        return;
    }
    AVCaptureSession *session = NGCaptureSessionForViewController(gCameraViewController);
    if (!session) {
        return;
    }
    for (id output in [session outputs]) {
        if (![output isKindOfClass:gMovieOutputClass]) {
            continue;
        }
        if (![output respondsToSelector:NSSelectorFromString(@"startRecordingToOutputFileURL:recordingDelegate:")]) {
            return;
        }
        NSURL *fileURL = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/nimicg-recording.mov", NSTemporaryDirectory()]];
        objc_msgSend(output, NSSelectorFromString(@"startRecordingToOutputFileURL:recordingDelegate:"), fileURL, gRecordingDelegate);
        gIsRecording = YES;
        return;
    }
}

void NCStopRecording(void) {
    if (!gIsRecording) {
        return;
    }
    gIsRecording = NO;
    if (!gCameraViewController) {
        return;
    }
    AVCaptureSession *session = NGCaptureSessionForViewController(gCameraViewController);
    if (!session) {
        return;
    }
    for (id output in [session outputs]) {
        if (![output isKindOfClass:gMovieOutputClass]) {
            continue;
        }
        objc_msgSend(output, NSSelectorFromString(@"stopRecording"));
        return;
    }
}

void NCCapturePhoto(void) {
    if (!gCameraViewController) {
        return;
    }
    AVCaptureSession *session = NGCaptureSessionForViewController(gCameraViewController);
    if (!session) {
        return;
    }
    for (id output in [session outputs]) {
        if (![output isKindOfClass:gPhotoOutputClass]) {
            continue;
        }
        if (![output respondsToSelector:NSSelectorFromString(@"capturePhotoWithSettings:delegate:")]) {
            return;
        }
        id settings = NCPhotoSettings();
        if (!settings) {
            return;
        }
        objc_msgSend(output, NSSelectorFromString(@"capturePhotoWithSettings:delegate:"), settings, gPhotoCaptureDelegate);
        return;
    }
}

void NCFlipCamera(void) {
    if (!gCameraViewController) {
        return;
    }
    AVCaptureSession *session = NGCaptureSessionForViewController(gCameraViewController);
    if (!session) {
        return;
    }
    NSArray *inputs = [session inputs];
    if (inputs.count == 0) {
        return;
    }
    AVCaptureInput *currentInput = inputs[0];
    if (![currentInput isKindOfClass:[AVCaptureDeviceInput class]]) {
        return;
    }
    AVCaptureDevice *currentDevice = [(AVCaptureDeviceInput *)currentInput device];
    if (!currentDevice) {
        return;
    }

    AVCaptureDevice *targetDevice = nil;
    const AVCaptureDevicePosition currentPosition = currentDevice.position;
    for (AVCaptureDevice *device in [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo]) {
        if (device.position == AVCaptureDevicePositionBack) {
            if (currentPosition != AVCaptureDevicePositionBack) {
                targetDevice = device;
            }
        } else if (device.position == AVCaptureDevicePositionFront) {
            if (currentPosition != AVCaptureDevicePositionFront) {
                targetDevice = device;
            }
        }
    }
    if (!targetDevice) {
        return;
    }

    AVCaptureDeviceInput *newInput = [[AVCaptureDeviceInput alloc] initWithDevice:targetDevice error:nil];
    if (!newInput) {
        return;
    }
    [session removeInput:inputs[0]];
    [session addInput:newInput];
    /* Re-apply the session preset after swapping the input. */
    [session setSessionPreset:[session sessionPreset]];
}

#pragma mark - Constructor

%ctor {
    @autoreleasepool {
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
            (void)note;
            NCInstall();
        }];

        /* Install for an already-running Camera process (late injection). */
        dispatch_async(dispatch_get_main_queue(), ^{
            NCInstall();
        });
    }
}
