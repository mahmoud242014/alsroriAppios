/// Switches for features whose screens exist but whose work does not.
///
/// A control that draws and does nothing is worse than a control that is not there: the member
/// taps it, nothing happens, and the app looks broken. Each of these hides a block until the work
/// behind it is finished and proven.

/// Sign in with Facebook / X / LinkedIn / VK / WordPress: the buttons and the site's flags exist,
/// the app has no flow behind them yet.
const bool kSocialLoginShipped = false;
