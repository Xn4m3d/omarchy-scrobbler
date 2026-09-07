// Pure helpers for xn4m3d.scrobbler. No Qt, no network.

var DEFAULT_IGNORE_PLAYERS = [
  "firefox",
  "firefox-esr",
  "librewolf",
  "chromium",
  "google-chrome",
  "chrome",
  "brave",
  "brave-browser",
  "brave-origin",
  "vivaldi",
  "microsoft-edge",
  "msedge",
  "zen",
  "zen-browser",
  "qutebrowser",
  "epiphany",
  "gnome-www-browser"
]

var MIN_TRACK_SEC = 30
var MAX_LISTEN_BEFORE_SCROBBLE_SEC = 240

function defaultConfig() {
  return {
    apiKey: "",
    apiSecret: "",
    sessionKey: "",
    username: "",
    requirePlaybackStream: true,
    ignoreBrowsers: true,
    ignorePlayers: DEFAULT_IGNORE_PLAYERS.slice(),
    scrobbleEnabled: true
  }
}

function parseConfig(raw) {
  var cfg = defaultConfig()
  var src = raw
  if (typeof raw === "string") {
    var text = String(raw || "").trim()
    if (!text) return cfg
    try {
      src = JSON.parse(text)
    } catch (e) {
      return cfg
    }
  }
  if (!src || typeof src !== "object") return cfg

  cfg.apiKey = String(src.apiKey || "")
  cfg.apiSecret = String(src.apiSecret || "")
  cfg.sessionKey = String(src.sessionKey || "")
  cfg.username = String(src.username || "")
  if (src.requirePlaybackStream !== undefined) cfg.requirePlaybackStream = src.requirePlaybackStream !== false
  if (src.ignoreBrowsers !== undefined) cfg.ignoreBrowsers = src.ignoreBrowsers !== false
  if (src.scrobbleEnabled !== undefined) cfg.scrobbleEnabled = src.scrobbleEnabled !== false
  if (Array.isArray(src.ignorePlayers) && src.ignorePlayers.length > 0) {
    var next = []
    for (var i = 0; i < src.ignorePlayers.length; i++) {
      var name = String(src.ignorePlayers[i] || "").trim().toLowerCase()
      if (name && next.indexOf(name) === -1) next.push(name)
    }
    if (next.length) cfg.ignorePlayers = next
  }
  return cfg
}

function hasKeys(cfg) {
  return !!(cfg && cfg.apiKey && cfg.apiSecret)
}

function hasSession(cfg) {
  return !!(cfg && cfg.sessionKey && cfg.username)
}

function playerAppLabel(player) {
  if (!player) return ""
  var dbus = String(player.dbusName || "")
  dbus = dbus.replace(/^org\.mpris\.MediaPlayer2\./, "")
  dbus = dbus.replace(/\.instance[0-9]+$/i, "")
  return String(player.desktopEntry || player.identity || dbus || "")
}

function normalizeLabel(value) {
  return String(value || "").toLowerCase().replace(/[^a-z0-9]+/g, "")
}

function isIgnorable(player, cfg) {
  if (!cfg || cfg.ignoreBrowsers === false) return false
  var label = normalizeLabel(playerAppLabel(player))
  if (!label) return false
  var list = cfg.ignorePlayers || DEFAULT_IGNORE_PLAYERS
  for (var i = 0; i < list.length; i++) {
    var key = normalizeLabel(list[i])
    if (!key) continue
    if (label === key || label.indexOf(key) !== -1 || key.indexOf(label) !== -1) return true
  }
  return false
}

function isAdvert(player) {
  if (!player) return true
  var artist = String(player.trackArtist || "").trim()
  var title = String(player.trackTitle || "").trim()
  if (!artist || !title) return true
  var blob = (artist + " " + title).toLowerCase()
  if (blob.indexOf("advertisement") !== -1) return true
  if (blob.indexOf("audio ad") !== -1) return true
  if (title.toLowerCase() === "advert") return true
  return false
}

function trackSignature(player) {
  if (!player) return ""
  return [
    player.trackTitle || "",
    player.trackArtist || "",
    player.trackAlbum || ""
  ].join("\u001f")
}

function playerKey(player) {
  if (!player) return ""
  return String(player.dbusName || player.desktopEntry || player.identity || "")
}

function sessionKey(player) {
  if (!player) return ""
  return playerKey(player) + "\u001f" + trackSignature(player)
}

function normalizeSeconds(value) {
  var n = Number(value)
  if (!isFinite(n) || n <= 0) return 0
  // MPRIS wire units are microseconds. Quickshell usually converts to
  // seconds, but a leaked µs value is 1e5+ for any real track.
  if (n > 10000) return n / 1000000
  return n
}

function thresholdSec(lengthSec) {
  var length = Number(lengthSec) || 0
  if (length <= 0) return MAX_LISTEN_BEFORE_SCROBBLE_SEC
  return Math.min(length / 2, MAX_LISTEN_BEFORE_SCROBBLE_SEC)
}

function isLongEnough(lengthSec) {
  var length = Number(lengthSec) || 0
  if (length <= 0) return true
  return length > MIN_TRACK_SEC
}

function shouldScrobble(lengthSec, listenedSec) {
  var listened = Number(listenedSec) || 0
  if (listened <= 0) return false
  if (!isLongEnough(lengthSec)) return false
  return listened >= thresholdSec(lengthSec)
}

function scrobblePayload(player, startedAtUnix, listenedSec) {
  if (!player) return null
  var artist = String(player.trackArtist || "").trim()
  var track = String(player.trackTitle || "").trim()
  if (!artist || !track) return null
  var length = normalizeSeconds(player.length)
  var payload = {
    artist: artist,
    track: track,
    timestamp: Number(startedAtUnix) || 0,
    duration: Math.round(length) || Math.round(Number(listenedSec) || 0)
  }
  var album = String(player.trackAlbum || "").trim()
  if (album) payload.album = album
  var albumArtist = String(player.trackAlbumArtist || "").trim()
  if (albumArtist) payload.albumArtist = albumArtist
  return payload
}

function nowPlayingPayload(player) {
  if (!player) return null
  var artist = String(player.trackArtist || "").trim()
  var track = String(player.trackTitle || "").trim()
  if (!artist || !track) return null
  var payload = { artist: artist, track: track }
  var album = String(player.trackAlbum || "").trim()
  if (album) payload.album = album
  var length = normalizeSeconds(player.length)
  if (length > 0) payload.duration = Math.round(length)
  return payload
}

function canWatch(player, cfg, hasPlaybackStream) {
  if (!player) return false
  if (!cfg || cfg.scrobbleEnabled === false) return false
  if (isAdvert(player)) return false
  if (isIgnorable(player, cfg)) return false
  if (cfg.requirePlaybackStream !== false && !hasPlaybackStream) return false
  return true
}

function parseHelperJson(raw) {
  var text = String(raw || "").trim()
  if (!text) return { ok: false, error: "empty helper output" }
  try {
    var parsed = JSON.parse(text)
    if (!parsed || typeof parsed !== "object") return { ok: false, error: "helper returned a non-object" }
    return parsed
  } catch (e) {
    return { ok: false, error: "helper returned invalid JSON" }
  }
}

function apiKeyHint(key) {
  var value = String(key || "")
  if (value.length < 8) return value ? "set" : ""
  return value.substring(0, 4) + "…" + value.substring(value.length - 4)
}

function lastfmSegment(value) {
  var text = String(value || "").trim()
  if (!text) return ""
  return encodeURIComponent(text).replace(/%20/g, "+")
}

function lastfmTrackUrl(artist, track, album) {
  var a = lastfmSegment(artist)
  var t = lastfmSegment(track)
  if (!a || !t) return ""
  var alb = String(album || "").trim()
  if (alb) return "https://www.last.fm/music/" + a + "/" + lastfmSegment(alb) + "/" + t
  return "https://www.last.fm/music/" + a + "/_/" + t
}

function lastfmUserUrl(username) {
  var u = lastfmSegment(username)
  if (!u) return ""
  return "https://www.last.fm/user/" + u
}

if (typeof module !== "undefined") {
  module.exports = {
    DEFAULT_IGNORE_PLAYERS: DEFAULT_IGNORE_PLAYERS,
    MIN_TRACK_SEC: MIN_TRACK_SEC,
    MAX_LISTEN_BEFORE_SCROBBLE_SEC: MAX_LISTEN_BEFORE_SCROBBLE_SEC,
    defaultConfig: defaultConfig,
    parseConfig: parseConfig,
    hasKeys: hasKeys,
    hasSession: hasSession,
    playerAppLabel: playerAppLabel,
    normalizeLabel: normalizeLabel,
    isIgnorable: isIgnorable,
    isAdvert: isAdvert,
    trackSignature: trackSignature,
    playerKey: playerKey,
    sessionKey: sessionKey,
    normalizeSeconds: normalizeSeconds,
    thresholdSec: thresholdSec,
    isLongEnough: isLongEnough,
    shouldScrobble: shouldScrobble,
    scrobblePayload: scrobblePayload,
    nowPlayingPayload: nowPlayingPayload,
    canWatch: canWatch,
    parseHelperJson: parseHelperJson,
    apiKeyHint: apiKeyHint,
    lastfmSegment: lastfmSegment,
    lastfmTrackUrl: lastfmTrackUrl,
    lastfmUserUrl: lastfmUserUrl
  }
}
