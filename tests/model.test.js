// Run with: deno run --allow-read tests/model.test.js

const source = Deno.readTextFileSync(new URL("../Model.js", import.meta.url))
const Model = new Function("module", source + "; return module.exports")({ exports: {} })

let failures = 0

function check(name, actual, expected) {
  const ok = JSON.stringify(actual) === JSON.stringify(expected)
  if (!ok) {
    failures++
    console.log("FAIL " + name + "\n  expected " + JSON.stringify(expected) + "\n  got      " + JSON.stringify(actual))
  }
}

check("empty config has no keys", Model.hasKeys(Model.parseConfig("")), false)
check("empty config has no session", Model.hasSession(Model.parseConfig("{}")), false)

const cfg = Model.parseConfig(JSON.stringify({
  apiKey: "k",
  apiSecret: "s",
  sessionKey: "sess",
  username: "cat",
  requirePlaybackStream: false
}))
check("parsed keys", Model.hasKeys(cfg), true)
check("parsed session", Model.hasSession(cfg), true)
check("requirePlaybackStream false is honoured", cfg.requirePlaybackStream, false)
check("ignoreBrowsers defaults on", cfg.ignoreBrowsers, true)

const spotify = { trackTitle: "Tellement bon", trackArtist: "Stupeflip", trackAlbum: "Stup Forever", desktopEntry: "spotify", dbusName: "org.mpris.MediaPlayer2.spotify", length: 201 }
check("spotify is not an advert", Model.isAdvert(spotify), false)
check("spotify is not ignored", Model.isIgnorable(spotify, cfg), false)
check("firefox is ignored", Model.isIgnorable({ desktopEntry: "firefox", trackTitle: "x", trackArtist: "y" }, cfg), true)
check("ignoreBrowsers off lets firefox through", Model.isIgnorable({ desktopEntry: "firefox" }, Object.assign({}, cfg, { ignoreBrowsers: false })), false)

check("missing artist is an advert", Model.isAdvert({ trackTitle: "Song" }), true)
check("Advertisement title is an advert", Model.isAdvert({ trackTitle: "Advertisement", trackArtist: "Spotify" }), true)

check("seconds pass through", Model.normalizeSeconds(201), 201)
check("microseconds convert", Model.normalizeSeconds(201000000), 201)
check("zero length is zero", Model.normalizeSeconds(0), 0)

check("half of 200s is 100", Model.thresholdSec(200), 100)
check("4 minute cap", Model.thresholdSec(600), 240)
check("unknown length uses 4 minutes", Model.thresholdSec(0), 240)

check("too short is not a scrobble", Model.shouldScrobble(20, 20), false)
check("half a 200s track scrobbles", Model.shouldScrobble(200, 100), true)
check("99s of a 200s track does not", Model.shouldScrobble(200, 99), false)
check("4 minutes of a long track scrobbles", Model.shouldScrobble(600, 240), true)
check("unknown length scrobbles at 4 minutes", Model.shouldScrobble(0, 240), true)
check("unknown length does not scrobble at 30s", Model.shouldScrobble(0, 30), false)

check("payload needs artist and title", Model.scrobblePayload({ trackTitle: "x" }, 1, 100), null)
const payload = Model.scrobblePayload(spotify, 1700000000, 120)
check("payload artist", payload.artist, "Stupeflip")
check("payload timestamp", payload.timestamp, 1700000000)
check("payload duration", payload.duration, 201)

check("canWatch requires stream when asked", Model.canWatch(spotify, Object.assign({}, cfg, { requirePlaybackStream: true }), false), false)
check("canWatch allows stream-backed spotify", Model.canWatch(spotify, Object.assign({}, cfg, { requirePlaybackStream: true }), true), true)
check("canWatch skips firefox", Model.canWatch({ trackTitle: "a", trackArtist: "b", desktopEntry: "firefox" }, cfg, true), false)
check("disabled scrobbling watches nothing", Model.canWatch(spotify, Object.assign({}, cfg, { scrobbleEnabled: false }), true), false)

check("api key hint", Model.apiKeyHint("abcdefghijklmnopqrstuvwxyz"), "abcd…wxyz")
check("track url uses plus for spaces", Model.lastfmTrackUrl("Stupeflip", "Tellement bon", ""), "https://www.last.fm/music/Stupeflip/_/Tellement+bon")
check("track url includes album when present", Model.lastfmTrackUrl("Stupeflip", "Tellement bon", "Stup Forever"), "https://www.last.fm/music/Stupeflip/Stup+Forever/Tellement+bon")
check("empty track has no url", Model.lastfmTrackUrl("Stupeflip", "", ""), "")
check("user url", Model.lastfmUserUrl("C4T"), "https://www.last.fm/user/C4T")
check("empty user has no url", Model.lastfmUserUrl("  "), "")
check("helper json garbage", Model.parseHelperJson("nope").ok, false)
check("helper json object", Model.parseHelperJson('{"ok":true}').ok, true)

if (failures) {
  console.log(failures + " failed")
  Deno.exit(1)
}
console.log("ok")
