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

/// Whether this build offers peer-to-peer money transfer and bank withdrawal.
///
/// Google Play treats an app that moves money between people, or pays it out to a bank account, as
/// a financial service, which needs a licence the app does not have. So the Play build ships with
/// this off: the send-money action, the withdraw action and the screens behind them are absent, and
/// nothing in that binary offers either. Wallet balance, Play Billing top-ups and gifts are
/// untouched, because those are ordinary in-app purchases.
///
/// One switch, so the licensed build turns both back on by itself: pass
/// --dart-define=WALLET_TRANSFER=true (the default) or drop the define. The site keeps every
/// capability it has; only the app build is narrowed.
const bool kWalletTransferEnabled = bool.fromEnvironment('WALLET_TRANSFER', defaultValue: true);
