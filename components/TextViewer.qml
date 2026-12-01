import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../replicant.js" as R

// The panel's reader: a diff, a restore preview, a health check or the whole
// output of an action. Text that is read, not interacted with, belongs in the
// panel next to what it describes, and not in a terminal that has to be
// dismissed. The six-line footer used to be the only place a preview went.
Rectangle {
  id: tv
  // The panel this belongs to. Every value and every action comes from it.
  property var panel
  visible: panel.viewerOpen
  color: Commons.Color.popups.background
  function resetScroll() {
    if (scroll) Qt.callLater(function() { scroll.contentY = 0 })
  }
  onVisibleChanged: if (visible) tv.resetScroll()
  Connections {
    target: tv.panel
    function onViewerTextChanged() { if (tv.visible) tv.resetScroll() }
  }

  // Clicks stop here, so nothing under the reader is pressed through it.
  MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

  Item {
    id: bar
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: Style.space(36)
    Text {
      anchors.left: parent.left
      anchors.right: nav.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      text: panel.viewerTitle
      color: panel.fg; font.family: panel.ff; font.pixelSize: Style.font.title
      font.bold: true; elide: Text.ElideMiddle
    }
    Row {
      id: nav
      anchors.right: copyBtn.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      visible: panel.viewerKind === "diff"
      Button {
        text: "Previous"; bordered: false
        foreground: panel.fg; fontFamily: panel.ff; fontSize: Style.font.caption
        tooltipText: "Previous changed entry"
        onClicked: panel.moveDiff(-1)
      }
      Button {
        text: "Next"; bordered: false
        foreground: panel.fg; fontFamily: panel.ff; fontSize: Style.font.caption
        tooltipText: "Next changed entry"
        onClicked: panel.moveDiff(1)
      }
    }
    Button {
      id: copyBtn
      anchors.right: closeBtn.left
      anchors.verticalCenter: parent.verticalCenter
      visible: (panel.viewerKind === "output" || panel.viewerKind === "diff") && panel.viewerText !== ""
      text: "Copy"; bordered: false
      foreground: panel.fg; fontFamily: panel.ff; fontSize: Style.font.caption
      tooltipText: "Copy the full text shown here"
      onClicked: panel.copyViewerText()
    }
    Button {
      id: closeBtn
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: "Close"; iconText: panel.icClose; bordered: false
      foreground: panel.fg; fontFamily: panel.ff
      tooltipText: "Back to the panel  (Esc)"
      onClicked: panel.closeViewer()
    }
  }
  PanelSeparator { id: sep; anchors.top: bar.bottom; width: parent.width }

  Flickable {
    id: scroll
    anchors.top: sep.bottom
    anchors.topMargin: Style.space(6)
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    contentWidth: width
    contentHeight: body.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
      id: body
      width: scroll.width
      Repeater {
        model: panel.viewerText.split("\n")
        delegate: Text {
          required property string modelData
          readonly property string role: R.lineRole(modelData, panel.viewerKind)
          text: modelData === "" ? " " : modelData
          width: body.width
          font.family: panel.mono
          font.pixelSize: Style.font.caption
          font.bold: role === "head"
          textFormat: Text.PlainText
          // Diff and output lines can both be monolithic tokens without a
          // natural break (a long hl.monitor line, a path, a URL), so both
          // wrap anywhere inside the reader instead of painting past its
          // edge where the clip cuts them off. WordWrap would leave such
          // tokens on one clipped line; WrapAnywhere fits the painted text
          // inside the delegate width, so it grows vertically and stays
          // reachable by vertical scroll. Colours still come from lineRole
          // per line, wrapped or not.
          wrapMode: Text.WrapAnywhere
          color: role === "add" || role === "ok" ? panel.okColor
               : role === "del" || role === "bad" ? Commons.Color.urgent
               : role === "hunk" || role === "accent" ? Commons.Color.accent
               : role === "warn" ? panel.warnColor
               : role === "dim" ? panel.dim
               : panel.fg
        }
      }
    }
  }
}
