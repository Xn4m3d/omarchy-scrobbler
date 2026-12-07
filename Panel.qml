import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "xn4m3d.scrobbler"
  ipcTarget: "xn4m3d.scrobbler"
  manageIpc: true

  property var scrobbler: null
  property int cursorIndex: 0
  property bool cursorActive: false
  property string draftApiKey: ""
  property string draftApiSecret: ""

  readonly property bool showInBar: setting("showInBar", true) === true
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color barIconColor: scrobbler && scrobbler.connected && scrobbler.scrobbleEnabled
    ? barForeground
    : Qt.darker(barForeground, 1.55)

  readonly property bool connected: scrobbler ? scrobbler.connected === true : false
  readonly property bool hasKeys: scrobbler ? scrobbler.hasKeys === true : false
  readonly property bool pendingAuth: scrobbler ? String(scrobbler.pendingToken || "") !== "" : false
  readonly property bool editingKeys: apiKeyField.activeFocus || apiSecretField.activeFocus
  readonly property bool headerHasCursor: cursorActive && cursorRow === "scrobble"
  readonly property string trackLabel: scrobbler && scrobbler.nowPlayingTitle
    ? (scrobbler.nowPlayingTitle + (scrobbler.nowPlayingArtist ? " — " + scrobbler.nowPlayingArtist : ""))
    : ""
  readonly property bool scrobblingLive: connected
    && scrobbler
    && scrobbler.scrobbleEnabled === true
    && scrobbler.watching === true
    && scrobbler.activePlayer
    && scrobbler.activePlayer.isPlaying === true

  readonly property var cursorRows: {
    var rows = []
    if (!connected) {
      rows.push("apiKey")
      rows.push("apiSecret")
      rows.push("save")
      if (pendingAuth) rows.push("confirm")
      else if (hasKeys || (draftApiKey !== "" && draftApiSecret !== "")) rows.push("authorize")
    } else {
      rows.push("scrobble")
      if (scrobbler && scrobbler.trackUrl) rows.push("openTrack")
      if (scrobbler && scrobbler.nowPlayingTitle) rows.push("love")
    }
    rows.push("showInBar")
    rows.push("requireStream")
    rows.push("ignoreBrowsers")
    if (connected) rows.push("disconnect")
    return rows
  }

  readonly property string cursorRow: cursorRows.length === 0
    ? ""
    : cursorRows[Math.max(0, Math.min(cursorIndex, cursorRows.length - 1))]

  component CompactOption: Item {
    id: opt
    property string name: ""
    property string label: ""
    property string hint: ""
    property bool checked: false
    signal clicked()

    width: parent ? parent.width : implicitWidth
    implicitHeight: labelRow.implicitHeight + (hintText.visible ? hintText.implicitHeight + Style.space(2) : 0)

    Row {
      id: labelRow
      width: parent.width
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        width: parent.width - optSwitch.implicitWidth - parent.spacing
        text: opt.label
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
        anchors.verticalCenter: parent.verticalCenter
      }

      ToggleSwitch {
        id: optSwitch
        checked: opt.checked
        interactive: false
        hasCursor: root.rowHasCursor(opt.name)
        foreground: root.foreground
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Text {
      id: hintText
      anchors.top: labelRow.bottom
      anchors.topMargin: Style.space(2)
      width: parent.width
      visible: opt.hint !== ""
      textFormat: Text.PlainText
      text: opt.hint
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.NoWrap
      elide: Text.ElideRight
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: opt.clicked()
      onEntered: root.focusRow(opt.name)
    }
  }

  function rowHasCursor(name) {
    return cursorActive && cursorRow === name
  }

  function focusRow(name) {
    var at = cursorRows.indexOf(name)
    if (at < 0) return
    cursorActive = true
    cursorIndex = at
  }

  function moveCursor(dy) {
    cursorActive = true
    if (cursorRows.length === 0) return
    cursorIndex = Math.max(0, Math.min(cursorRows.length - 1, cursorIndex + dy))
  }

  function activateCursor() {
    var name = cursorRow
    if (name === "apiKey") { apiKeyField.forceActiveFocus(); return }
    if (name === "apiSecret") { apiSecretField.forceActiveFocus(); return }
    if (name === "save") { saveKeys(); return }
    if (name === "authorize") { if (scrobbler) scrobbler.authorize(); return }
    if (name === "confirm") { if (scrobbler) scrobbler.confirmAuth(); return }
    if (name === "scrobble") { toggleOption("scrobbleEnabled"); return }
    if (name === "openTrack") { if (scrobbler) scrobbler.openTrack(); return }
    if (name === "love") { if (scrobbler) scrobbler.loveCurrent(scrobbler.loved === true); return }
    if (name === "showInBar") { setShowInBar(!showInBar); return }
    if (name === "requireStream") { toggleOption("requirePlaybackStream"); return }
    if (name === "ignoreBrowsers") { toggleOption("ignoreBrowsers"); return }
    if (name === "disconnect") { if (scrobbler) scrobbler.logout(); return }
  }

  function bindService() {
    if (!bar || !bar.shell || typeof bar.shell.serviceFor !== "function") return
    var svc = bar.shell.serviceFor("xn4m3d.scrobbler")
    if (svc) scrobbler = svc
  }

  function persistSettings(patch) {
    var entry = { id: root.moduleName }
    for (var key in settings) if (key !== "id") entry[key] = settings[key]
    for (var p in patch) entry[p] = patch[p]
    if (bar && bar.shell && typeof bar.shell.updateEntryInline === "function")
      bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function setShowInBar(value) {
    persistSettings({ showInBar: value === true })
  }

  function toggleOption(name) {
    if (!scrobbler || typeof scrobbler.setOption !== "function") return
    var current = name === "scrobbleEnabled" ? scrobbler.scrobbleEnabled
      : name === "requirePlaybackStream" ? scrobbler.requirePlaybackStream
      : name === "ignoreBrowsers" ? scrobbler.ignoreBrowsers
      : true
    scrobbler.setOption(name, !current)
  }

  function saveKeys() {
    if (!scrobbler) return
    scrobbler.saveKeys(draftApiKey, draftApiSecret)
    draftApiSecret = ""
  }

  function openLastFmApi() {
    Qt.openUrlExternally("https://www.last.fm/api/account/create")
  }

  function focusHero() {
    focusRow("scrobble")
  }

  // Stay visible even when the bar icon is off, so Setup → Scrobbler can
  // still summon the panel. The slot collapses to zero width instead.
  implicitWidth: showInBar ? button.implicitWidth : 0
  implicitHeight: showInBar ? button.implicitHeight : 0

  onOpenedChanged: if (opened) {
    cursorActive = false
    cursorIndex = 0
    bindService()
    if (scrobbler && scrobbler.refresh) scrobbler.refresh()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  Component.onCompleted: bindService()

  Timer {
    interval: 400
    running: root.scrobbler === null
    repeat: true
    onTriggered: root.bindService()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    visible: root.showInBar
    bar: root.bar
    text: ""
    tooltipText: root.connected
      ? (root.trackLabel || ("Scrobbler · " + root.scrobbler.username))
      : "Scrobbler · not connected"
    foreground: root.barIconColor
    onPressed: function(buttonCode) {
      if (!root.scrobbler) {
        root.toggle()
        return
      }
      if (buttonCode === Qt.MiddleButton)
        root.scrobbler.loveCurrent(root.scrobbler.loved === true)
      else if (buttonCode === Qt.RightButton) {
        if (root.scrobbler.trackUrl) root.scrobbler.openTrack()
        else root.scrobbler.openProfile()
      } else
        root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(320))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.editingKeys
      onMoveRequested: function(dx, dy) {
        if (dy === 0) return
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.moveCursor(dy)
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (!root.scrobbler) return
        if (t === "t" || t === "T") root.scrobbler.openTrack()
        else if (t === "p" || t === "P") root.scrobbler.openProfile()
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(8)

        Item {
          id: header
          width: parent.width
          implicitHeight: hero.implicitHeight

          function focusHero() { root.focusHero() }

          PanelHero {
            id: hero
            width: parent.width
            title: "Scrobbler"
            meta: root.connected
              ? (root.scrobblingLive ? "Scrobbling" : (root.scrobbler.scrobbleEnabled ? "Ready" : "Paused"))
              : (root.hasKeys ? "Authorize Last.fm" : "Connect Last.fm")
            detail: root.connected ? root.scrobbler.username : ""
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconSize: Style.font.title
            iconOpacity: root.connected && root.scrobbler.scrobbleEnabled ? 1.0 : 0.55
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: ""
                color: root.connected ? root.foreground : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
              }
            }
            trailingControl: root.connected ? scrobbleSwitch : null
          }

          MouseArea {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(0, parent.width - hero.trailingInset)
            enabled: root.connected
            hoverEnabled: enabled
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (root.scrobbler) root.scrobbler.openProfile()
          }

          SequentialAnimation {
            id: scrobblePulse
            running: root.opened && root.scrobblingLive
            loops: Animation.Infinite
            PropertyAnimation {
              target: hero
              property: "metaOpacity"
              to: 0.35
              duration: 900
              easing.type: Easing.InOutQuad
            }
            PropertyAnimation {
              target: hero
              property: "metaOpacity"
              to: 1.0
              duration: 900
              easing.type: Easing.InOutQuad
            }
            onRunningChanged: if (!running) hero.metaOpacity = 1.0
          }
        }

        Text {
          visible: root.scrobbler && (root.scrobbler.actionStatus || root.scrobbler.lastError)
          width: parent.width
          textFormat: Text.PlainText
          text: root.scrobbler && root.scrobbler.actionStatus
            ? root.scrobbler.actionStatus
            : (root.scrobbler ? root.scrobbler.lastError : "")
          color: root.scrobbler && root.scrobbler.actionStatus ? root.dim : root.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          wrapMode: Text.NoWrap
        }

        Column {
          visible: !root.connected
          width: parent.width
          spacing: Style.space(6)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "Get a key at last.fm/api — callback URL blank."
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openLastFmApi()
            }
          }

          TextField {
            id: apiKeyField
            width: parent.width
            placeholderText: root.hasKeys ? "API key · saved" : "API key"
            text: root.draftApiKey
            foreground: root.foreground
            font.family: root.fontFamily
            verticalPadding: Style.spacing.controlPaddingY
            hasCursor: root.rowHasCursor("apiKey") && !activeFocus
            onTextChanged: if (text !== root.draftApiKey) root.draftApiKey = text
            onHoveredChanged: if (hovered) root.focusRow("apiKey")
            Keys.onEscapePressed: function(event) { keyCatcher.forceActiveFocus(); event.accepted = true }
            Keys.onReturnPressed: function(event) { apiSecretField.forceActiveFocus(); event.accepted = true }
          }

          TextField {
            id: apiSecretField
            width: parent.width
            placeholderText: root.hasKeys ? "Shared secret · saved" : "Shared secret"
            text: root.draftApiSecret
            password: true
            foreground: root.foreground
            font.family: root.fontFamily
            verticalPadding: Style.spacing.controlPaddingY
            hasCursor: root.rowHasCursor("apiSecret") && !activeFocus
            onTextChanged: if (text !== root.draftApiSecret) root.draftApiSecret = text
            onHoveredChanged: if (hovered) root.focusRow("apiSecret")
            Keys.onEscapePressed: function(event) { keyCatcher.forceActiveFocus(); event.accepted = true }
            Keys.onReturnPressed: function(event) { root.saveKeys(); keyCatcher.forceActiveFocus(); event.accepted = true }
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            Button {
              id: saveButton
              width: (parent.width - parent.spacing) / 2
              text: "Save"
              foreground: root.foreground
              bordered: true
              hasCursor: root.rowHasCursor("save")
              enabled: root.draftApiKey !== "" && root.draftApiSecret !== ""
              opacity: enabled ? 1 : 0.45
              onClicked: root.saveKeys()
              onHovered: function(on) { if (on) root.focusRow("save") }
            }

            Button {
              id: authorizeButton
              width: (parent.width - parent.spacing) / 2
              text: root.pendingAuth ? "Confirm" : "Authorize"
              foreground: root.foreground
              hasCursor: root.rowHasCursor(root.pendingAuth ? "confirm" : "authorize")
              enabled: root.hasKeys
              opacity: enabled ? 1 : 0.45
              onClicked: {
                if (!root.scrobbler) return
                if (root.pendingAuth) root.scrobbler.confirmAuth()
                else root.scrobbler.authorize()
              }
              onHovered: function(on) { if (on) root.focusRow(root.pendingAuth ? "confirm" : "authorize") }
            }
          }
        }

        Item {
          id: trackRow
          visible: root.connected
          width: parent.width
          implicitHeight: Math.max(trackLabels.implicitHeight, trackActions.implicitHeight)

          Column {
            id: trackLabels
            anchors.left: parent.left
            anchors.right: trackActions.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.trackLabel || "Nothing playing"
              color: root.trackLabel ? root.foreground : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: root.trackLabel !== ""
              elide: Text.ElideRight
            }

            Text {
              visible: root.scrobbler && root.scrobbler.lastScrobbled !== ""
              width: parent.width
              textFormat: Text.PlainText
              text: root.scrobbler ? root.scrobbler.lastScrobbled : ""
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Row {
            id: trackActions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            visible: root.scrobbler && root.scrobbler.nowPlayingTitle !== ""

            PanelActionButton {
              iconText: ""
              tooltipText: "Open on Last.fm"
              foreground: root.foreground
              fontFamily: root.fontFamily
              hasCursor: root.rowHasCursor("openTrack")
              onClicked: if (root.scrobbler) root.scrobbler.openTrack()
              onHovered: function(on) { if (on) root.focusRow("openTrack") }
            }

            PanelActionButton {
              iconText: ""
              tooltipText: root.scrobbler && root.scrobbler.loved ? "Unlove" : "Love"
              foreground: root.scrobbler && root.scrobbler.loved ? root.urgent : root.foreground
              fontFamily: root.fontFamily
              hasCursor: root.rowHasCursor("love")
              onClicked: if (root.scrobbler) root.scrobbler.loveCurrent(root.scrobbler.loved === true)
              onHovered: function(on) { if (on) root.focusRow("love") }
            }
          }

          MouseArea {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: trackActions.left
            enabled: root.scrobbler && root.scrobbler.trackUrl !== ""
            hoverEnabled: enabled
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (root.scrobbler) root.scrobbler.openTrack()
            onEntered: if (enabled) root.focusRow("openTrack")
          }
        }

        PanelSeparator { foreground: root.foreground }

        Column {
          width: parent.width
          spacing: Style.space(4)

          CompactOption {
            name: "showInBar"
            label: "Show in bar"
            hint: "Optional. Off does not stop scrobbling."
            checked: root.showInBar
            onClicked: root.setShowInBar(!root.showInBar)
          }

          CompactOption {
            name: "requireStream"
            label: "Only real playback"
            checked: root.scrobbler ? root.scrobbler.requirePlaybackStream : true
            onClicked: root.toggleOption("requirePlaybackStream")
          }

          CompactOption {
            name: "ignoreBrowsers"
            label: "Ignore browsers"
            checked: root.scrobbler ? root.scrobbler.ignoreBrowsers : true
            onClicked: root.toggleOption("ignoreBrowsers")
          }
        }

        Text {
          visible: root.connected
          width: parent.width
          textFormat: Text.PlainText
          text: "Disconnect"
          color: root.rowHasCursor("disconnect") ? root.foreground : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          horizontalAlignment: Text.AlignHCenter

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (root.scrobbler) root.scrobbler.logout()
            onEntered: root.focusRow("disconnect")
          }
        }
      }
    }
  }

  Component {
    id: scrobbleSwitch
    ToggleSwitch {
      id: powerSwitch
      checked: root.scrobbler ? root.scrobbler.scrobbleEnabled : true
      busy: root.scrobbler ? root.scrobbler.busy : false
      hasCursor: root.headerHasCursor
      foreground: root.foreground
      onHovered: function(on) { if (on) header.focusHero() }
      onToggled: root.toggleOption("scrobbleEnabled")

      PanelToolTip {
        visible: powerSwitch.containsMouse
        text: root.scrobbler && root.scrobbler.scrobbleEnabled ? "Stop scrobbling" : "Scrobble to Last.fm"
        fontFamily: root.fontFamily
      }
    }
  }
}
