import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null

  property var cfg: Model.defaultConfig()
  property string lastError: ""
  property string actionStatus: ""
  property string pendingToken: ""
  property string lastScrobbled: ""
  property int queueLength: 0
  property bool loved: false

  property var mediaService: null
  property string watchKey: ""
  property var watchPayload: null
  property real watchLength: 0
  property real listenedSec: 0
  property int startedAt: 0
  property bool nowPlayingSent: false
  property bool scrobbled: false
  property real lastTickMs: 0

  property var jobs: []
  property var currentJob: null

  readonly property string helperPath: {
    var dir = manifest && manifest.__sourceDir ? String(manifest.__sourceDir) : ""
    if (dir) return dir + "/bin/lastfm"
    return Quickshell.env("HOME") + "/.config/omarchy/plugins/xn4m3d.scrobbler/bin/lastfm"
  }
  readonly property string configPath: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/scrobbler.json"
  readonly property bool hasKeys: Model.hasKeys(cfg)
  readonly property bool hasSession: Model.hasSession(cfg)
  readonly property string username: cfg && cfg.username ? String(cfg.username) : ""
  readonly property bool connected: hasKeys && hasSession
  readonly property bool scrobbleEnabled: cfg && cfg.scrobbleEnabled !== false
  readonly property bool requirePlaybackStream: !cfg || cfg.requirePlaybackStream !== false
  readonly property bool ignoreBrowsers: !cfg || cfg.ignoreBrowsers !== false
  readonly property bool busy: helper.running
  readonly property var activePlayer: mediaService ? mediaService.activePlayer : null
  readonly property string nowPlayingTitle: activePlayer ? String(activePlayer.trackTitle || "") : ""
  readonly property string nowPlayingArtist: activePlayer ? String(activePlayer.trackArtist || "") : ""
  readonly property string nowPlayingAlbum: activePlayer && activePlayer.trackAlbum ? String(activePlayer.trackAlbum) : ""
  readonly property string trackUrl: Model.lastfmTrackUrl(nowPlayingArtist, nowPlayingTitle, nowPlayingAlbum)
  readonly property string profileUrl: Model.lastfmUserUrl(username)
  readonly property bool watching: watchKey !== "" && !scrobbled

  function bindMedia() {
    if (!shell || typeof shell.serviceFor !== "function") return
    var svc = shell.serviceFor("omarchy.media")
    if (svc) mediaService = svc
  }

  function applyConfigText(raw) {
    cfg = Model.parseConfig(raw)
  }

  function refresh() {
    configFile.reload()
    runHelper(["status"], function(result) {
      if (result && result.ok) queueLength = Number(result.queueLength || 0)
    })
  }

  function flash(message) {
    actionStatus = String(message || "")
    actionTimer.restart()
  }

  function runHelper(args, done) {
    jobs = jobs.concat([{ args: args, done: done }])
    pump()
  }

  function pump() {
    if (helper.running || jobs.length === 0) return
    var next = jobs[0]
    var rest = []
    for (var i = 1; i < jobs.length; i++) rest.push(jobs[i])
    jobs = rest
    currentJob = next
    helper.command = [helperPath].concat(next.args)
    helper.running = true
  }

  function handleHelperExit(exitCode) {
    var raw = String(helperStdout.text || "")
    var parsed = Model.parseHelperJson(raw)
    if (exitCode !== 0 && (!parsed || parsed.ok !== true)) {
      lastError = String((parsed && parsed.error) || helperStderr.text || "Last.fm helper failed")
      if (parsed && parsed.reauth) {
        cfg = Object.assign({}, cfg, { sessionKey: "", username: "" })
        flash("Last.fm session expired — authorize again")
      }
    } else {
      lastError = parsed && parsed.ok === false ? String(parsed.error || "") : ""
      if (parsed && parsed.queueLength !== undefined) queueLength = Number(parsed.queueLength || 0)
      if (parsed && parsed.remaining !== undefined) queueLength = Number(parsed.remaining || 0)
    }
    var job = currentJob
    currentJob = null
    if (job && typeof job.done === "function") job.done(parsed, exitCode)
    pump()
  }

  function saveKeys(apiKey, apiSecret) {
    runHelper(["set-keys", "--api-key", String(apiKey || ""), "--api-secret", String(apiSecret || "")], function(result) {
      refresh()
      if (result && result.ok) flash("API keys saved")
    })
  }

  function setOption(name, value) {
    var flag = name === "requirePlaybackStream" ? "--require-playback-stream"
      : name === "ignoreBrowsers" ? "--ignore-browsers"
      : name === "scrobbleEnabled" ? "--scrobble-enabled"
      : ""
    if (!flag) return
    var next = Object.assign({}, cfg)
    next[name] = value === true
    cfg = next
    runHelper(["config-set", flag, value ? "true" : "false"], function() { refresh() })
  }

  function authorize() {
    if (!hasKeys) {
      lastError = "Save an API key and shared secret first"
      return
    }
    runHelper(["auth-token"], function(result) {
      if (!result || !result.ok || !result.url) return
      pendingToken = String(result.token || "")
      Qt.openUrlExternally(result.url)
      flash("Authorize in the browser, then confirm")
    })
  }

  function confirmAuth() {
    if (!pendingToken) {
      lastError = "Start authorization first"
      return
    }
    runHelper(["auth-session", "--token", pendingToken], function(result) {
      pendingToken = ""
      refresh()
      if (result && result.ok) {
        flash("Connected as " + String(result.username || username))
        considerTrack()
      }
    })
  }

  function logout() {
    runHelper(["logout"], function() {
      pendingToken = ""
      resetSession()
      refresh()
      flash("Disconnected")
    })
  }

  function openUrl(url) {
    var target = String(url || "")
    if (!target) return false
    Qt.openUrlExternally(target)
    return true
  }

  function openTrack() {
    if (!openUrl(trackUrl)) {
      lastError = "No track to open on Last.fm"
      return false
    }
    flash("Opened track on Last.fm")
    return true
  }

  function openProfile() {
    if (!openUrl(profileUrl)) {
      lastError = "Connect Last.fm to open your profile"
      return false
    }
    flash("Opened Last.fm profile")
    return true
  }

  function loveCurrent(unlove) {
    var payload = Model.nowPlayingPayload(activePlayer)
    if (!payload) return
    var args = ["love", "--json", JSON.stringify(payload)]
    if (unlove) args.push("--unlove")
    runHelper(args, function(result) {
      if (result && result.ok) {
        loved = !unlove
        flash(unlove ? "Unloved" : "Loved")
      }
    })
  }

  function currentHasStream() {
    if (!mediaService || !activePlayer) return false
    if (typeof mediaService.playerHasPlaybackStream !== "function") return true
    return mediaService.playerHasPlaybackStream(activePlayer) === true
  }

  function resetSession() {
    watchKey = ""
    watchPayload = null
    watchLength = 0
    listenedSec = 0
    startedAt = 0
    nowPlayingSent = false
    scrobbled = false
    lastTickMs = 0
    loved = false
  }

  function closeSession() {
    if (watchKey && !scrobbled && connected && Model.shouldScrobble(watchLength, listenedSec))
      submitCurrent()
    resetSession()
  }

  function openSession(player) {
    if (!Model.canWatch(player, cfg, currentHasStream())) {
      resetSession()
      return
    }
    watchKey = Model.sessionKey(player)
    watchLength = Model.normalizeSeconds(player.length)
    listenedSec = 0
    startedAt = Math.floor(Date.now() / 1000)
    watchPayload = Model.scrobblePayload(player, startedAt, 0)
    nowPlayingSent = false
    scrobbled = false
    lastTickMs = player && player.isPlaying ? Date.now() : 0
    loved = false
    if (player && player.isPlaying) sendNowPlaying()
  }

  function sendNowPlaying() {
    if (!connected || nowPlayingSent) return
    var payload = Model.nowPlayingPayload(activePlayer)
    if (!payload) return
    nowPlayingSent = true
    runHelper(["nowplaying", "--json", JSON.stringify(payload)], function() {})
  }

  function submitCurrent() {
    if (!connected || scrobbled || !watchPayload) return
    var payload = {
      artist: watchPayload.artist,
      track: watchPayload.track,
      timestamp: startedAt
    }
    if (watchPayload.album) payload.album = watchPayload.album
    if (watchPayload.albumArtist) payload.albumArtist = watchPayload.albumArtist
    payload.duration = Math.round(watchLength || listenedSec || 0)
    scrobbled = true
    lastScrobbled = payload.artist + " — " + payload.track
    runHelper(["submit", "--json", JSON.stringify(payload)], function(result) {
      if (result && result.ok) flash("Scrobbled " + lastScrobbled)
    })
  }

  function considerTrack() {
    if (!connected || !scrobbleEnabled) {
      if (watchKey) resetSession()
      return
    }
    var player = activePlayer
    var key = Model.sessionKey(player)
    if (key !== watchKey) {
      closeSession()
      if (player) openSession(player)
      return
    }
    if (player && player.isPlaying && !nowPlayingSent) sendNowPlaying()
  }

  function onPlayingChanged() {
    if (!activePlayer || !activePlayer.isPlaying) {
      lastTickMs = 0
      return
    }
    if (!watchKey) considerTrack()
    lastTickMs = Date.now()
    if (!nowPlayingSent) sendNowPlaying()
  }

  function tick() {
    if (!watchKey || scrobbled) return
    if (!activePlayer || !activePlayer.isPlaying) {
      lastTickMs = 0
      return
    }
    var now = Date.now()
    if (lastTickMs > 0) listenedSec += (now - lastTickMs) / 1000.0
    lastTickMs = now
    if (Model.shouldScrobble(watchLength, listenedSec)) submitCurrent()
  }

  Component.onCompleted: {
    bindMedia()
    refresh()
    runHelper(["flush"], function() {})
  }

  onActivePlayerChanged: considerTrack()
  onCfgChanged: considerTrack()

  Timer {
    interval: 400
    running: root.mediaService === null
    repeat: true
    onTriggered: root.bindMedia()
  }

  Timer {
    interval: 1000
    running: root.watchKey !== "" && root.connected
    repeat: true
    onTriggered: root.tick()
  }

  Timer {
    id: actionTimer
    interval: 2400
    repeat: false
    onTriggered: root.actionStatus = ""
  }

  Connections {
    target: root.activePlayer
    function onIsPlayingChanged() { root.onPlayingChanged() }
    function onTrackTitleChanged() { root.considerTrack() }
    function onTrackArtistChanged() { root.considerTrack() }
    function onTrackAlbumChanged() { root.considerTrack() }
    function onTrackChanged() { root.considerTrack() }
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyConfigText(text())
    onLoadFailed: root.applyConfigText("")
  }

  Process {
    id: helper
    running: false
    command: []
    stdout: StdioCollector { id: helperStdout; waitForEnd: true }
    stderr: StdioCollector { id: helperStderr; waitForEnd: true }
    onExited: function(exitCode) { root.handleHelperExit(exitCode) }
  }

  IpcHandler {
    target: "scrobbler"

    function status(): string {
      return JSON.stringify({
        connected: root.connected,
        username: root.username,
        title: root.nowPlayingTitle,
        artist: root.nowPlayingArtist,
        album: root.nowPlayingAlbum,
        trackUrl: root.trackUrl,
        profileUrl: root.profileUrl,
        watching: root.watching,
        lastScrobbled: root.lastScrobbled,
        queueLength: root.queueLength,
        lastError: root.lastError
      })
    }

    function authorize(): string { root.authorize(); return "ok" }
    function confirm(): string { root.confirmAuth(); return "ok" }
    function logout(): string { root.logout(); return "ok" }
    function love(): string { root.loveCurrent(false); return "ok" }
    function openTrack(): string { return root.openTrack() ? "ok" : "none" }
    function openProfile(): string { return root.openProfile() ? "ok" : "none" }
    function ping(): string { return "ok" }
  }
}
