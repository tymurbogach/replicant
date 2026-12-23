import QtQuick

// Every text in this plugin. A plain Text guesses its format, and a file name
// or a commit subject shaped like markup would then load an image from the
// network or draw a link. The panel shows words that other people wrote, so
// nothing here is ever markup.
Text { textFormat: Text.PlainText }
