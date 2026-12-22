/// Whether calls go over the site's own signalling instead of Agora.
///
/// One switch, read in two places: which engine the call screens build, and whether a ticket needs
/// Agora's fields to be usable. It stays false until the site turns its own call path on, because a
/// call between the app and a website user only connects when both ends speak the same signalling.
bool socketCallsEnabled = false;
