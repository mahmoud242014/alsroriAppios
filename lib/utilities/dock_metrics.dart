/// The floating bottom dock's height including the gap under it (64 bar + 14 gap).
///
/// It lives here so a sheet that has to sit clear of the dock can ask for the height without
/// importing the dock itself: RootDockOverlay draws it, and anything that needs the number
/// reads it from here. One value, so the two can never drift apart.
const double kDockBarHeight = 78;
