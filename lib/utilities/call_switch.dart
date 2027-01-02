/// Whether calls go over the site's own signalling instead of Agora.
///
/// One switch, read in two places: which engine the call screens build, and whether a ticket needs
/// Agora's fields to be usable.
///
/// On, by the owner's decision of 2/1: the call has to run on his own server, not on Agora. The
/// site's realtime server relays `type: "call"` to every socket of the target uid and answers
/// `call_undelivered` when the person has none, and the app speaks exactly that shape.
///
/// What has not happened yet is a proven two-account round trip on the socket: the last attempt
/// (call 266) had the answer written to the site's row while the caller's screen never read it,
/// and that is why this was off. It goes on now with a line for every signal on the panel and on
/// the site, so the next call says where it stopped instead of failing quietly.
///
/// Agora stays behind this switch rather than being removed: the call screen only knows
/// [CallEngine], so turning this back off changes the engine and nothing else.
bool socketCallsEnabled = true;
