/// Which way the app is allowed to take money for wallet balance.
///
/// Google's payments policy treats a wallet top-up on Android as an in-app purchase, and the
/// alternative billing programmes do not cover Egypt, so the Android build sells balance through
/// Play Billing and through nothing else. This is a compile-time constant rather than a runtime
/// check on purpose: with the bank route compiled out, the Android binary carries no screen, no
/// route and no string that offers to pay anywhere else.
///
/// The website keeps every method it has. Other builds keep the bank route, which is what the
/// default says.
const bool kBankTopupEnabled = bool.fromEnvironment('WALLET_BANK_TOPUP', defaultValue: true);
