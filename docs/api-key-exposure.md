# The site API key inside the app

The app signs every call to the site with a key and a secret that are compiled
into it (`lib/common/config.dart`), and the signature is an HMAC over the
request (`lib/utilities/functions.dart`, the `x-api-key` header). The repository
that holds them is public. So the pair is readable by anyone who looks, and
anyone can then call the site's API the way the app does.

This is not a bug in one screen. It is how the site's API authenticates a client
that cannot keep a secret, and it has to be a decision, not a patch.

## What rotating it involves

1. A new key and secret from the site's API settings.
2. A new app build carrying them, published and installed. Old builds keep the
   old pair forever.
3. A decision on the site about the old pair, because every installed app uses
   it.

## The three ways, and what each costs

**Leave it.** No work, no breakage. The exposure stays: the pair is public, and
what it can do is whatever the site's API lets an unauthenticated-but-signed
client do, which is mostly the public reads plus whatever the API trusts the
client for.

**Hard cutover.** New pair in the app and on the site at the same moment. Clean
and final. Every phone running a build older than the cutover stops working
until it updates, and there is no way to tell those people except by them
noticing. For a site with real users that is the worst outcome of the three.

**Rotate with an overlap.** The site accepts the old pair and the new one for a
window, the app ships the new pair, and after the window the old one is removed.
Nothing breaks, and the exposure ends for anyone who updated. It costs a change
on the site (two pairs accepted at once, which the site's stock API settings do
not do) plus one release and a wait of however long the window is.

**Move the secret off the client.** The app calls a small endpoint on the site
that signs on the server, so no secret ships in any build. This ends the whole
class of problem instead of resetting it, and it is the only option that stays
true after the next leak. It is also the largest: a new server route, a change
to how every call is made, and a build that is incompatible with the site's
current API shape until the site side lands first.

## What I would not do

Rotate the secret on the site while builds in the wild still carry it, without
an overlap, and call it fixed. That is the option that breaks the app for the
person holding the phone, and it is the reason this is a decision rather than a
task.

## What is needed to decide

- Whether the site can accept two key pairs at once, even temporarily. That
  single fact decides between the overlap and the hard cutover.
- How many installs are on a build older than the change, if that is knowable at
  all, because that is who the hard cutover breaks.

## The decision (recorded)

**Leave the pair alone for now. The fix is removing the secret from the client, and it happens
before the app is published.**

The reasoning, so it can be held to:

- Rotating buys nothing on its own. The secret is compiled into every APK, so anyone holding an
  APK can read it whether or not it is also in the repository. Rotating while the app still ships
  a secret just publishes a new secret.
- Making the repository private does not help either: the public release links are how the app is
  installed. Cutting those off to hide a key is the wrong trade.
- So the only change that ends the exposure is the one where the app carries no secret at all, and
  the window to do it cheaply is before launch, when there are no strangers' installs to break.

### Pre-launch item: the client stops signing

Before the app is published, the app signs nothing itself. It calls a small site endpoint that
mints what the API needs for that one request, and no shared secret ships in any build.

What has to exist on the site first:

1. A route that authenticates the app by something that is not a shipped secret (the account's own
   auth token, a short-lived token issued per session, or an app attestation), and answers with
   whatever the API call needs.
2. The stock API's signature check relaxed for that path only, so the minted call is the one the
   API trusts, not the app's HMAC over a compiled-in secret.
3. A stated lifetime for what it mints, so a leaked answer is worth nothing after minutes rather
   than forever.

Until that lands:

- Nothing new in the app depends on the key pair.
- No additional secret joins it in the repository.
