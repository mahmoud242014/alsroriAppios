/// Features the app draws buttons for that the site does not answer yet.
///
/// A button whose route the site does not answer promises something that cannot happen, so it stays
/// off until the site has the route; the flag is the one place to turn it back on.
///
/// The live door's routes are answered (confirmed by the site worker on 1/1): the app had them with
/// an underscore (`live/request_access`) where the site spells them with a hyphen
/// (`live/request-access`), which is why they looked missing.
const bool kLiveBattles = false;
const bool kLiveStageRequests = true;
const bool kFamilyRequests = false;
const bool kInvitations = false;
