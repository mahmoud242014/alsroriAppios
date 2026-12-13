#import <Foundation/Foundation.h>
#import <Flutter/Flutter.h>

/// A writable video frame hook for the Agora engine.
///
/// The Flutter plugin hands raw frames to Dart read-only, so the frame is reached here instead,
/// through the SDK's own C++ media engine, on the engine object the plugin already created.
@interface FrameProbe : NSObject

/// Registers the hook on the engine behind [handle] and turns the painted band on or off.
/// 0 means the hook is in place; a negative number is a failure code.
+ (int)installWithHandle:(long)handle on:(BOOL)on;

/// Frames seen, frames per second, size and pixel format, as one line.
+ (NSString *)stats;

/// Wires the "alsrori/frame_probe" channel, so Dart can turn the hook on and read it back.
+ (void)attachTo:(NSObject<FlutterBinaryMessenger> *)messenger;

@end
