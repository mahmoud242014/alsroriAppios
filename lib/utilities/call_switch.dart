/// Whether calls go over the site's own signalling instead of Agora.
///
/// One switch, read in two places: which engine the call screens build, and whether a ticket needs
/// Agora's fields to be usable.
///
/// Off, and back to Agora: the socket path has never been proven to deliver an answer. Call 266
/// shows the shape of it - the callee's HTTP answer wrote `answered = 1`, `duration = 31` to the
/// site's row, while the caller's screen still read "answer received: not received" and sat on
/// «جارِ الاتصال». A path that is not verified may not be the default over one that worked.
///
/// The switch stays so the socket work can be finished and proven later: the call screen only
/// knows [CallEngine], so turning this on changes the engine and nothing else.
bool socketCallsEnabled = false;
