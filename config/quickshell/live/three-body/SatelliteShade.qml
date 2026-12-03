// Legibility for what is drawn over the satellite view (the HUD, the sun markers), without a box:
// every glyph and line gets a soft dark halo, a blurred shadow of its own shape with no offset, so
// text reads over a bright cloud deck or a sun and the halo vanishes over dark space. Put the
// overlay inside it. (The HUD itself, Hud.qml, is untouched.)
import QtQuick
import QtQuick.Effects

Item {
    id: shade
    property real strength: 0.9                     // the halo's opacity where the text is opaque
    property real spread: 1.0                       // its reach: 1 = about 28 px on a 1600 px high screen
    layer.enabled: strength > 0
    layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: "black"
        shadowOpacity: shade.strength
        shadowBlur: 1.0
        blurMax: Math.max(4, Math.round(28 * shade.spread * shade.height / 1600))
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
        autoPaddingEnabled: false
    }
}
