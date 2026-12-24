import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

// Compact, forecast-first weather surface. Shared by the clock drawer and desktop widgets.
// Framed is enabled only when the card is a standalone desktop widget.
Item {
    id: card

    property bool framed: false
    property bool stats: true
    property int sel: 0
    property bool animate: false   // the host turns this on only while the card is on screen

    implicitWidth: 460
    implicitHeight: stats ? 330 : 260

    readonly property bool ok: Weather.enabled && Weather.ready
    readonly property var day: sel > 0 && sel < Weather.days.length ? Weather.days[sel] : null
    readonly property bool wide: width >= 720 && height >= 420
    readonly property real s: wide ? 1 : Math.max(0.64, Math.min(width / 520, 1.08))
    readonly property string unit: Preferences.weatherUnit === "f" ? "F" : "C"
    readonly property string heroTemp: day
        ? (isNaN(day.hi) ? "–" : Math.round(day.hi) + "°")
        : (isNaN(Weather.temp) ? "–" : Math.round(Weather.temp) + "°")
    readonly property string highTemp: day ? deg(day.hi) : deg(Weather.hi)
    readonly property string lowTemp: day ? deg(day.lo) : deg(Weather.lo)
    readonly property int activeCode: day ? day.code : Weather.code
    readonly property string activeDescription: day ? conditionName(day.code) : Weather.description

    function deg(value) { return isNaN(value) ? "–" : Math.round(value) + "°" }
    function dayName(date, index) {
        if (index === 0) return "Today"
        const d = new Date(String(date) + "T12:00:00")
        return isNaN(d.getTime()) ? "" : d.toLocaleDateString(Qt.locale(), "ddd")
    }
    function conditionName(code) {
        if (code === 0) return "Clear"
        if (code <= 2) return "Partly cloudy"
        if (code === 3) return "Cloudy"
        if (code === 45 || code === 48) return "Fog"
        if (code === 65 || code === 67 || code === 82) return "Heavy rain"
        if (code >= 51 && code <= 64 || code === 66 || code === 80 || code === 81) return "Rain"
        if (code >= 71 && code <= 77 || code === 85 || code === 86) return "Snow"
        if (code >= 95) return "Thunderstorm"
        return "Cloudy"
    }

    onSelChanged: {
        if (sel < 0) sel = 0
        if (Weather.days.length > 0 && sel >= Weather.days.length) sel = 0
    }
    Connections {
        target: Weather
        function onDaysChanged() {
            if (card.sel >= Weather.days.length) card.sel = 0
        }
    }

    readonly property real weekMin: Weather.days.reduce((m, d) => isNaN(d.lo) ? m : Math.min(m, d.lo), 1000)
    readonly property real weekMax: Weather.days.reduce((m, d) => isNaN(d.hi) ? m : Math.max(m, d.hi), -1000)
    function frac(v) { return isNaN(v) ? 0 : Math.max(0, Math.min(1, (v - weekMin) / Math.max(1, weekMax - weekMin))) }
    function tempColor(v) {
        const c = Preferences.weatherUnit === "f" ? (v - 32) * 5 / 9 : v
        return c < 5 ? "#5ac8fa" : c < 15 ? "#63d9b4" : c < 22 ? "#b7d96b" : c < 28 ? "#ffcc33" : c < 34 ? "#ff9f0a" : "#ff6b4a"
    }
    function hourName(time, i) {
        if (i === 0) return "Now"
        const h = Number(String(time).slice(11, 13))
        return Preferences.clock24h ? String(h).padStart(2, "0") : (h % 12 || 12) + (h < 12 ? " AM" : " PM")
    }
    readonly property var statValues: [
        { label: "Humidity", value: isNaN(Weather.humidity) ? "–" : Math.round(Weather.humidity) + "%" },
        { label: "Wind", value: isNaN(Weather.wind) ? "–" : Math.round(Weather.wind) + " " + Weather.windUnit },
        { label: "Chance of rain", value: Weather.rain < 0 ? "–" : Math.round(Weather.rain) + "%" },
        { label: Weather.sunset !== "" ? "Sunset" : "Feels like", value: Weather.sunset !== "" ? Weather.sunset : deg(Weather.feels) }
    ]

    signal egg(string text)

    // ---- little lines, picked by the sky -------------------------------------------
    property int lineSeed: 0
    readonly property var lines: ({
        sun: ["What a beautiful day. You match it.", "The sun showed up. So did you.", "Golden outside, hope it is in here too.",
              "The sun has no chill today. Sunscreen is your love language.", "SPF 50, or become a well-done toast."],
        moon: ["The moon is up. Be gentle with yourself.", "Quiet sky, soft night. Sleep well.", "Same moon over everyone you miss."],
        partly: ["A few clouds, still a lovely day.", "The sun is playing peekaboo with you."],
        cloud: ["Grey sky, warm heart.", "Clouds are just the sky wearing a blanket."],
        fog: ["Take it slow. The view will come back.", "The world is in soft focus today."],
        rain: ["Good day for chai and someone you like.", "Rain outside, cosy inside.", "Share the umbrella. You know who with."],
        pour: ["The sky has a lot of feelings today.", "Stay in. Call someone you love."],
        snow: ["Every flake is a tiny love letter.", "Cold hands, warm heart."],
        storm: ["Loud sky. You are safe in here, stay close.", "Thunder is just clouds being dramatic."]
    })
    // ---- jokes: the targets are the weather and you ---------------------------------
    property bool roast: false
    property string said: ""          // a tapped joke, shown until the line is tapped again
    property int jokeSeed: 0
    property int lineTaps: 0
    readonly property var jokes: ({
        temp: ["This number is higher than your motivation.", "You're not glowing, you're leaking.",
               "Perfect day to go out. Anyway, enjoy your terminal.", "Dress for the weather. Pyjamas count, apparently."],
        "Humidity": ["Congratulations, you're now soup.", "The air is 90% drama today.", "Your hair has filed a complaint."],
        "Wind": ["Free hairstyle, no refunds.", "Hold on to your dignity. It's light.", "The wind also thinks you should go outside."],
        "Chance of rain": ["Finally, a shower for some people.", "Take an umbrella. You'll forget it anyway.", "The sky might cry. It saw your screen time."],
        "Sunset": ["The sun is leaving. It saw your tab count.", "Sunset soon. Another day of touching zero grass."],
        "Feels like": ["Feels like you should close that config file.", "Feelings? From a weather app? Bold."]
    })
    function joke(key) {
        const pool = jokes[key] || jokes.temp
        said = pool[jokeSeed++ % pool.length]
        if (!wide) egg(said)
    }
    function lineTap() {
        said = ""
        tapReset.restart()
        if (++lineTaps < 3) { lineSeed++; return }
        lineTaps = 0
        roast = !roast
        jokeSeed = 0
        egg(roast ? "roast mode on" : "roast mode off")
    }
    readonly property string line: {
        if (said !== "") return said
        const pool = roast ? jokes.temp : (lines[heroIcon.kind] || lines.cloud)
        return pool[lineSeed % pool.length]
    }

    // ---- entrance and easter eggs ---------------------------------------------------
    property real intro: 1
    NumberAnimation { id: introAnim; target: card; property: "intro"; from: 0; to: 1; duration: Motion.panel(700); easing.type: Easing.OutCubic }
    onAnimateChanged: if (animate) { lineSeed = Math.floor(Math.random() * 1000); introAnim.restart() }
    function stage(i) { return Math.max(0, Math.min(1, intro * 2 - i * 0.12)) }

    property int iconTaps: 0
    property int placeTaps: 0
    Timer { id: tapReset; interval: 1400; onTriggered: { card.iconTaps = 0; card.placeTaps = 0; card.lineTaps = 0 } }
    function iconTap() {
        hop.restart()
        tapReset.restart()
        if (++iconTaps < 5) return
        iconTaps = 0
        whirl.restart()
        egg(heroIcon.kind === "moon" ? "goodnight, moon" : "you found the sky's ticklish spot")
    }
    function placeTap() {
        tapReset.restart()
        if (++placeTaps < 3) return
        placeTaps = 0
        egg("wherever you are, hope it is kind to you")
    }

    component Label: Text {
        color: Look.ink
        font.family: Look.font
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    component Tile: Rectangle {
        radius: Theme.r(22)
        color: Colors.fill2
    }

    Rectangle {
        anchors.fill: parent
        visible: card.framed
        radius: Look.rCard
        color: Look.card
        border.width: Preferences.bw(Surface.borderWidth)
        border.color: Surface.border
    }

    Item {
        id: body
        anchors.fill: parent
        anchors.margins: (card.wide ? 4 : 18) * card.s
        visible: card.ok

        Item {
            id: hero
            width: card.wide ? Math.round(body.width * 0.4) : body.width
            height: card.wide ? body.height - statGrid.height - 12
                              : body.height - strip.height - (card.stats ? statGrid.height + 8 : 0) - 8

            Column {
                anchors.left: parent.left
                anchors.leftMargin: card.wide ? 10 : 0
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - anchors.leftMargin
                spacing: 2 * card.s

                Row {
                    spacing: 8 * card.s
                    Label {
                        width: Math.min(implicitWidth, hero.width - 50)
                        text: Weather.place || "Local forecast"
                        font.pixelSize: (card.wide ? 20 : 15) * card.s
                        font.weight: Font.Medium
                        MouseArea { anchors.fill: parent; onClicked: card.placeTap() }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰑐"
                        opacity: refreshArea.containsMouse ? 1 : 0.4
                        rotation: spin.turns * 360
                        QtObject { id: spin; property int turns: 0 }
                        Behavior on rotation { NumberAnimation { duration: Motion.widget(600); easing.type: Easing.OutCubic } }
                        MouseArea {
                            id: refreshArea
                            anchors.fill: parent
                            anchors.margins: -8
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { spin.turns++; Weather.refresh() }
                        }
                    }
                }
                Row {
                    spacing: 18 * card.s
                    Label {
                        text: card.heroTemp
                        font.pixelSize: Math.min((card.wide ? 112 : 70) * card.s, Math.max(30, hero.height * 0.48))
                        font.weight: Font.Thin
                        scale: tempArea.pressed ? 0.985 : 1
                        Behavior on scale { NumberAnimation { duration: Motion.widget(130); easing.type: Easing.OutCubic } }
                        MouseArea {
                            id: tempArea
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: card.joke("temp")
                        }
                    }
                    WeatherIcon {
                        id: heroIcon
                        transform: Translate { id: lift }
                        SequentialAnimation {
                            id: hop
                            NumberAnimation { target: lift; property: "y"; to: -10; duration: Motion.widget(140); easing.type: Easing.OutCubic }
                            NumberAnimation { target: lift; property: "y"; to: 0; duration: Motion.widget(420); easing.type: Easing.OutBounce }
                        }
                        NumberAnimation { id: whirl; target: heroIcon; property: "rotation"; from: 0; to: 360; duration: Motion.widget(900); easing.type: Easing.InOutCubic }
                        anchors.verticalCenter: parent.verticalCenter
                        size: Math.min((card.wide ? 100 : 62) * card.s, Math.max(30, hero.height * 0.45))
                        code: card.activeCode
                        isDay: card.day ? true : Weather.isDay
                        animate: card.animate
                        onActivated: { card.iconTap(); Weather.refresh() }
                    }
                }
                Label {
                    width: parent.width
                    text: card.day ? card.dayName(card.day.date, card.sel) + " · " + card.activeDescription : card.activeDescription
                    font.pixelSize: (card.wide ? 17 : 13) * card.s
                    font.weight: Font.Medium
                }
                Label {
                    width: parent.width
                    color: Look.inkDim
                    text: "H:" + card.highTemp + "  L:" + card.lowTemp
                        + (card.day || isNaN(Weather.feels) ? "" : "  ·  Feels like " + card.deg(Weather.feels))
                }
                Label {   // tap for another line
                    visible: card.wide
                    width: parent.width
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    topPadding: 10
                    text: card.line
                    color: Colors.wallAccent
                    font.italic: true
                    opacity: card.stage(3)
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: card.lineTap() }
                }
            }
        }

        Grid {
            id: statGrid
            visible: card.wide || card.stats
            columns: card.wide ? 2 : 4
            spacing: 8
            width: hero.width
            y: card.wide ? body.height - height : hero.height
            Repeater {
                model: card.statValues
                Tile {
                    required property var modelData
                    required property int index
                    opacity: card.stage(index)
                    scale: (statHover.hovered ? 1.04 : 1) * (0.9 + 0.1 * card.stage(index))
                    Behavior on scale { NumberAnimation { duration: Motion.widget(180); easing.type: Easing.OutCubic } }
                    HoverHandler { id: statHover }
                    TapHandler { onTapped: card.joke(modelData.label) }
                    width: (statGrid.width - (statGrid.columns - 1) * statGrid.spacing) / statGrid.columns
                    height: (card.wide ? 76 : 46) * card.s
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        x: (card.wide ? 16 : 8) * card.s
                        width: parent.width - x * 2
                        spacing: 3
                        Label { width: parent.width; text: modelData.label; color: Look.inkFaint; font.pixelSize: (card.wide ? 12 : 9) * card.s }
                        Label { width: parent.width; text: modelData.value; font.pixelSize: (card.wide ? 22 : 12) * card.s }
                    }
                }
            }
        }

        // hourly + 7-day, the large layout
        Item {
            visible: card.wide
            x: hero.width + 12
            width: body.width - x
            height: body.height

            Tile {
                id: hourly
                width: parent.width
                height: Weather.hours.length > 0 ? 108 : 0
                visible: height > 0
                ListView {
                    id: hourList
                    anchors.fill: parent
                    anchors.margins: 8
                    orientation: ListView.Horizontal
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    model: Weather.hours
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: hourList.width / 9
                        height: hourList.height
                        Label { anchors.horizontalCenter: parent.horizontalCenter; y: 6; text: card.hourName(modelData.time, index); color: Look.inkDim; font.pixelSize: 11 }
                        WeatherIcon { anchors.centerIn: parent; size: 30; enabled: false; code: modelData.code; isDay: modelData.isDay }
                        Label { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; text: card.deg(modelData.temp); font.pixelSize: 15 }
                    }
                }
            }

            Tile {
                y: hourly.visible ? hourly.height + 8 : 0
                width: parent.width
                height: parent.height - y

                Column {
                    id: dayList
                    anchors.fill: parent
                    anchors.margins: 8
                    Repeater {
                        model: Weather.days
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            width: dayList.width
                            height: dayList.height / Math.max(1, Weather.days.length)
                            opacity: card.stage(index)

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.r(12)
                                color: Theme.alpha(Look.ink, card.sel === row.index ? 0.1 : rowArea.containsMouse ? 0.05 : 0)
                                Behavior on color { ColorAnimation { duration: Motion.widget(170) } }
                            }
                            Label { x: 12; width: 60; anchors.verticalCenter: parent.verticalCenter; text: card.dayName(row.modelData.date, row.index); font.weight: Font.Medium }
                            WeatherIcon { x: 80; anchors.verticalCenter: parent.verticalCenter; size: 28; enabled: false; code: row.modelData.code }
                            Label { x: 118; width: 40; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; text: card.deg(row.modelData.lo); color: Look.inkFaint }
                            Rectangle {
                                id: track
                                x: 170
                                width: parent.width - x - 62
                                height: 5
                                radius: 2.5
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.alpha(Look.ink, 0.1)
                                Rectangle {
                                    x: track.width * card.frac(row.modelData.lo)
                                    width: Math.max(height, (track.width * card.frac(row.modelData.hi) - x) * card.stage(row.index))
                                    height: parent.height
                                    radius: parent.radius
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: card.tempColor(row.modelData.lo) }
                                        GradientStop { position: 1; color: card.tempColor(row.modelData.hi) }
                                    }
                                }
                                Rectangle {  // where the temperature is right now
                                    visible: row.index === 0 && !isNaN(Weather.temp)
                                    width: 9; height: 9; radius: 4.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: track.width * card.frac(Weather.temp) - width / 2
                                    color: Look.ink
                                    border.width: 2
                                    border.color: Theme.cBg
                                }
                            }
                            Label { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: card.deg(row.modelData.hi) }
                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: card.sel = row.index
                            }
                        }
                    }
                }
                Label {
                    anchors.centerIn: parent
                    visible: Weather.days.length === 0
                    color: Look.inkFaint
                    text: "No daily forecast from " + Weather.provider.name
                }
            }
        }

        // 7-day strip, the small layout
        Row {
            id: strip
            visible: !card.wide
            anchors.bottom: parent.bottom
            width: parent.width
            height: 76 * card.s
            Repeater {
                model: Weather.days
                delegate: Item {
                    id: cell
                    required property var modelData
                    required property int index
                    width: strip.width / Math.max(1, Weather.days.length)
                    height: strip.height
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: Theme.r(14)
                        color: Theme.alpha(Look.ink, card.sel === cell.index ? 0.1 : 0)
                        Behavior on color { ColorAnimation { duration: Motion.widget(170) } }
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: 3 * card.s
                        Label { anchors.horizontalCenter: parent.horizontalCenter; text: card.dayName(cell.modelData.date, cell.index); color: Look.inkDim; font.pixelSize: 10 * card.s }
                        WeatherIcon { anchors.horizontalCenter: parent.horizontalCenter; size: 24 * card.s; enabled: false; code: cell.modelData.code }
                        Label { anchors.horizontalCenter: parent.horizontalCenter; text: card.deg(cell.modelData.hi) + " " + card.deg(cell.modelData.lo); font.pixelSize: 10 * card.s }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: card.sel = cell.index }
                }
            }
        }
    }

    Column {
        anchors.centerIn: parent
        visible: !card.ok
        spacing: 10
        width: Math.min(parent.width - 40, 420)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Weather.enabled ? "󰖐" : "󰖙"
            color: Look.inkFaint
            font.family: Look.font
            font.pixelSize: 54
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: !Weather.enabled ? "Weather is off. Turn it on in Settings → Weather."
                : (Weather.error !== "" ? Weather.error : "Fetching the forecast…")
            color: Look.inkDim
            font.family: Look.font
            font.pixelSize: 14
        }
    }
}
