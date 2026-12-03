// SatelliteShade.qml's halo as a layer effect: every glyph and line of what it is put on gets a soft
// dark shadow of its own shape, with no offset, so the HUD reads over the bright planet in the
// satellite view. Picture.qml puts it on the HUD's layer (by name, behind Qt.createComponent: if this
// file is missing the HUD simply has no halo) while the satellite view is on screen.
import QtQuick
import QtQuick.Effects

MultiEffect {
    property real strength: 0.9                     // the halo's opacity where the text is opaque
    shadowEnabled: true
    shadowColor: "black"
    shadowOpacity: strength
    shadowBlur: 1.0
    blurMax: Math.max(4, Math.round(28 * height / 1600))
    shadowHorizontalOffset: 0
    shadowVerticalOffset: 0
    autoPaddingEnabled: false
}
