/// Features the app draws buttons for that the site does not answer yet.
///
/// Each of these routes answers 404 to both GET and POST on alsrori.com, so a button behind it
/// promises something that cannot happen. They stay off until the site has the route; the flag is
/// the one place to turn them back on.
const bool kLiveBattles = false;
const bool kLiveStageRequests = false;
const bool kFamilyRequests = false;
const bool kInvitations = false;
