/* Alsrori call stats tap.
 *
 * Paste this in the browser console on the site's call page BEFORE starting or accepting the call,
 * then make the call. Every 2 seconds it prints one line per peer connection:
 *
 *   [alr-stats] {"ice":"connected","conn":"connected","sent":{"audio":"12.3kB/95p"},"recv":{"audio":"11.8kB/91p"},"pair":"..."}
 *
 * What the numbers mean when the call is black and silent:
 *   sent.audio/sent.video empty   -> this side is not sending: the camera or the mic never got
 *                                    attached, so the other end has nothing to show.
 *   recv.* empty while the other side shows sent.* growing
 *                                 -> the bytes arrive at the server and never leave it, which is a
 *                                    server or TURN problem, not the phone.
 *   both sides empty              -> the two ends never agreed a media path: ICE never succeeded,
 *                                    so check "ice" and "pair" on both.
 *   bytes growing both ways and still black
 *                                 -> the media is flowing and the picture is being dropped by the
 *                                    player, which is a page problem.
 *
 * Stop it with __alrStats.stop().
 */
(() => {
  if (window.__alrStats) { console.warn('[alr-stats] already running'); return; }
  const pcs = new Set();
  const Native = window.RTCPeerConnection;
  function Wrapped(...args) {
    const pc = new Native(...args);
    pcs.add(pc);
    pc.addEventListener('iceconnectionstatechange', () => {
      console.log('[alr-stats] ice ->', pc.iceConnectionState);
    });
    pc.addEventListener('track', (e) => {
      console.log('[alr-stats] remote track', e.track && e.track.kind);
    });
    return pc;
  }
  Wrapped.prototype = Native.prototype;
  Object.setPrototypeOf(Wrapped, Native);
  window.RTCPeerConnection = Wrapped;

  const fmt = (o) => Object.keys(o).length ? JSON.stringify(o) : '';
  const timer = setInterval(async () => {
    for (const pc of pcs) {
      try {
        const s = await pc.getStats();
        const out = { ice: pc.iceConnectionState, conn: pc.connectionState, sent: {}, recv: {} };
        const byId = {};
        s.forEach((r) => { byId[r.id] = r; });
        s.forEach((r) => {
          if (r.type === 'outbound-rtp' && r.kind) {
            out.sent[r.kind] = ((r.bytesSent || 0) / 1024).toFixed(1) + 'kB/' + (r.packetsSent || 0) + 'p';
          }
          if (r.type === 'inbound-rtp' && r.kind) {
            out.recv[r.kind] = ((r.bytesReceived || 0) / 1024).toFixed(1) + 'kB/' + (r.packetsReceived || 0) + 'p';
          }
          if (r.type === 'candidate-pair' && r.state === 'succeeded') {
            const l = byId[r.localCandidateId] || {};
            const rm = byId[r.remoteCandidateId] || {};
            out.pair = (l.candidateType || '?') + ' -> ' + (rm.candidateType || '?');
          }
        });
        console.log('[alr-stats]', JSON.stringify(out));
      } catch (e) { /* a closed connection throws; the next tick skips it */ }
    }
  }, 2000);

  window.__alrStats = {
    pcs,
    stop() {
      clearInterval(timer);
      window.RTCPeerConnection = Native;
      delete window.__alrStats;
      console.log('[alr-stats] stopped');
    },
  };
  console.log('[alr-stats] tap on, start the call now');
})();
