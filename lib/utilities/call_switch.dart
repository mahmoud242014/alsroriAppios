/// Whether calls go over the site's own signalling instead of Agora.
///
/// One switch, read in two places: which engine the call screens build, and whether a ticket needs
/// Agora's fields to be usable.
///
/// On: the site's call page runs `alsrori-rtc.js` (offer/answer/ICE over its own socket, ICE from
/// `rtc_ice.php`), and it does not use Agora at all. The app has to speak that same signalling or
/// the two ends sit in different media rooms: the call rings, both sides see "connected", and no
/// track ever arrives in either direction. That was the defect the client hit.
bool socketCallsEnabled = true;
