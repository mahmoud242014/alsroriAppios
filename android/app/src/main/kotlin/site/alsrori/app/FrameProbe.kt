package site.alsrori.app

/// The native video frame hook. The frame itself is reached in C++, because the Flutter Agora
/// plugin only offers a read-only copy of it to Dart.
object FrameProbe {
    init {
        System.loadLibrary("frame_probe")
    }

    /// Registers the hook on the engine behind [handle] and turns the painted band on or off.
    /// Returns 0 when the hook is in place, a negative number when it is not.
    external fun install(handle: Long, on: Boolean): Int

    /// Frames seen, frames per second, the size and the pixel format, as one line of text.
    external fun stats(): String
}
