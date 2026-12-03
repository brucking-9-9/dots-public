// The light of the dive (Picture.qml loads this for the dive only). Once the camera has
// the planet in the middle of the view, an atmosphere glows around its disc and grows
// with it; then the planet's light spreads from the centre and fills the view, a
// saturated sky blue that deepens as the camera goes down into the air (the end is a
// deep blue: the frame the lock screen hands over to the desktop). A dive that is not
// aimed (the planet off to the side) only gets the light, in a deeper blue.
// Plain QtQuick (radial gradients from QtQuick.Shapes, a rectangle): no shader, no layer.
import QtQuick
import QtQuick.Shapes

Item {
    id: haze
    property real p: 0              // 0..1 of the dive
    property bool aimed: true       // false: the camera stays where it is, so only the light comes, and sooner
    property real disc: 0           // the planet's radius on screen, px
    // the satellite view's dive (Picture.qml): straight down from low orbit, the ground filling the view
    // from early on (no disc to glow round), so the light comes from a quarter of the way
    property bool sink: false
    function ramp(a, b, x) { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); }
    readonly property real air: aimed && disc > 0 ? ramp(0.24, 0.4, p) : 0
    readonly property real bloom: sink ? ramp(0.25, 0.8, p) : aimed ? ramp(0.5, 0.86, p) : ramp(0.05, 0.7, p)
    readonly property real veil: sink ? ramp(0.62, 0.9, p) : aimed ? ramp(0.7, 0.9, p) : ramp(0.45, 0.88, p)
    readonly property real reach: Math.hypot(width, height) / 2     // centre to corner
    // the veil's colour: the planet's sky (a saturated blue, the HUD's #97c3ff deepened) going down to
    // a deep blue over the last of the dive
    readonly property color sky: Qt.rgba(0.27, 0.55, 0.96, 1)       // #468cf5
    readonly property color deep: Qt.rgba(0.06, 0.18, 0.47, 1)      // #102e78
    readonly property real down: ramp(sink ? 0.7 : (aimed ? 0.78 : 0.7), 1.0, p)
    readonly property color veilColor: Qt.rgba(sky.r + (deep.r - sky.r) * down, sky.g + (deep.g - sky.g) * down,
                                               sky.b + (deep.b - sky.b) * down, 1)

    component Glow: Shape {
        id: glow
        property real radius: 1
        default property alias stops: grad.stops
        anchors.fill: parent
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                id: grad
                centerX: haze.width / 2; centerY: haze.height / 2
                focalX: centerX; focalY: centerY
                centerRadius: Math.max(1, glow.radius)
            }
            startX: 0; startY: 0
            PathLine { x: haze.width; y: 0 }
            PathLine { x: haze.width; y: haze.height }
            PathLine { x: 0; y: haze.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // the atmosphere: nothing over the middle of the disc, bright at its edge (0.6 of this
    // gradient's radius), thinning out to nothing beyond it
    Glow {
        visible: haze.air > 0 && haze.veil < 1
        opacity: haze.air
        radius: haze.disc / 0.6
        GradientStop { position: 0; color: Qt.rgba(0.82, 0.92, 1, 0) }
        GradientStop { position: 0.36; color: Qt.rgba(0.82, 0.92, 1, 0.05) }
        GradientStop { position: 0.57; color: Qt.rgba(0.86, 0.94, 1, 0.62) }
        GradientStop { position: 0.61; color: Qt.rgba(0.70, 0.86, 1, 0.58) }
        GradientStop { position: 0.76; color: Qt.rgba(0.36, 0.64, 1, 0.22) }
        GradientStop { position: 1; color: Qt.rgba(0.29, 0.60, 1, 0) }
    }
    // the light spreading from the centre: blue-white in the middle, the sky's blue round it
    Glow {
        visible: haze.bloom > 0 && haze.veil < 1 && (haze.aimed || haze.sink)
        opacity: haze.bloom
        radius: haze.reach * (0.3 + 1.6 * haze.bloom)
        GradientStop { position: 0; color: Qt.rgba(0.76, 0.88, 1, 1) }
        GradientStop { position: 0.28; color: Qt.rgba(0.47, 0.71, 1, 0.9) }
        GradientStop { position: 0.62; color: Qt.rgba(0.24, 0.50, 0.95, 0.55) }
        GradientStop { position: 1; color: Qt.rgba(0.16, 0.38, 0.86, 0) }
    }
    // … not aimed (only the light comes, over whatever is in view): the deeper blue, no white in it
    Glow {
        visible: haze.bloom > 0 && haze.veil < 1 && !haze.aimed && !haze.sink
        opacity: haze.bloom
        radius: haze.reach * (0.3 + 1.6 * haze.bloom)
        GradientStop { position: 0; color: Qt.rgba(0.33, 0.60, 1, 1) }
        GradientStop { position: 0.3; color: Qt.rgba(0.20, 0.44, 0.92, 0.85) }
        GradientStop { position: 0.65; color: Qt.rgba(0.10, 0.27, 0.70, 0.5) }
        GradientStop { position: 1; color: Qt.rgba(0.06, 0.16, 0.45, 0) }
    }
    Rectangle {
        anchors.fill: parent
        color: haze.veilColor
        opacity: haze.veil
        visible: opacity > 0
    }
}
