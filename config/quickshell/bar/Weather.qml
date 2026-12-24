// Weather.qml - current weather for the bar and the clock drawer's Weather tab.
//
// Providers live in the `providers` table below. Each one says how to build its request URL and how
// to turn its JSON into { temp, feels, hi, lo, code, isDay, place } (code = WMO weather code). To add
// another service, add an entry there and its id to `providerOrder`; the Settings chips, the key
// field and the fetching pick it up. Open-Meteo needs no key; the others use a key saved in Settings
// (stored in secrets.json, never in preferences.json).
//
// Location: weatherLat / weatherLon from Settings -> Weather -> Location, or (0, 0) = guessed once
// from your IP address (ipwho.is). Refreshes every 15 minutes while enabled.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Singleton {
    id: root

    readonly property bool enabled: Preferences.weatherEnabled
    readonly property bool fahrenheit: Preferences.weatherUnit === "f"

    // ---- providers ------------------------------------------------------------------
    readonly property var providerOrder: ["open-meteo", "openweathermap", "weatherapi"]
    readonly property var providers: ({
        "open-meteo": {
            name: "Open-Meteo", needsKey: false, keyUrl: "",
            url: function (lat, lon, f, key) {
                return "https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon
                    + "&current=temperature_2m,apparent_temperature,weather_code,is_day,relative_humidity_2m,wind_speed_10m"
                    + "&hourly=temperature_2m,weather_code,is_day"
                    + "&daily=temperature_2m_max,temperature_2m_min,weather_code,precipitation_probability_max,sunrise,sunset&timezone=auto"
                    + (f ? "&temperature_unit=fahrenheit&wind_speed_unit=mph" : "")
            },
            parse: function (j, f) {
                if (typeof j.current.temperature_2m !== "number") return null
                const d = j.daily, days = []
                for (let i = 0; i < Math.min(7, d.time.length); i++)
                    days.push({ date: d.time[i], hi: d.temperature_2m_max[i], lo: d.temperature_2m_min[i],
                                code: d.weather_code[i], rain: d.precipitation_probability_max ? d.precipitation_probability_max[i] : -1 })
                const h = j.hourly, hours = []
                if (h) {
                    const now = String(j.current.time).slice(0, 13)
                    const start = Math.max(0, h.time.findIndex(t => t.slice(0, 13) === now))
                    for (let i = start; i < Math.min(start + 24, h.time.length); i++)
                        hours.push({ time: h.time[i], temp: h.temperature_2m[i], code: h.weather_code[i], isDay: h.is_day[i] === 1 })
                }
                return { hours: hours, temp: j.current.temperature_2m, feels: j.current.apparent_temperature,
                         hi: d.temperature_2m_max[0], lo: d.temperature_2m_min[0],
                         code: j.current.weather_code, isDay: j.current.is_day === 1, place: "",
                         humidity: j.current.relative_humidity_2m, wind: j.current.wind_speed_10m,
                         rain: days.length ? days[0].rain : -1,
                         sunrise: d.sunrise ? String(d.sunrise[0]).slice(11, 16) : "",
                         sunset: d.sunset ? String(d.sunset[0]).slice(11, 16) : "", days: days }
            }
        },
        "openweathermap": {
            name: "OpenWeatherMap", needsKey: true, keyUrl: "openweathermap.org/api",
            url: function (lat, lon, f, key) {
                return "https://api.openweathermap.org/data/2.5/weather?lat=" + lat + "&lon=" + lon
                    + "&units=" + (f ? "imperial" : "metric") + "&appid=" + encodeURIComponent(key)
            },
            parse: function (j, f) {
                if (typeof j.main.temp !== "number") return null
                return { temp: j.main.temp, feels: j.main.feels_like, hi: j.main.temp_max, lo: j.main.temp_min,
                         code: root.owmToWmo(j.weather[0].id), isDay: String(j.weather[0].icon).slice(-1) !== "n",
                         place: j.name || "" }
            }
        },
        "weatherapi": {
            name: "WeatherAPI.com", needsKey: true, keyUrl: "weatherapi.com",
            url: function (lat, lon, f, key) {
                return "https://api.weatherapi.com/v1/forecast.json?key=" + encodeURIComponent(key)
                    + "&q=" + lat + "," + lon + "&days=3&aqi=no&alerts=no"   // the free plan only allows 3 forecast days
            },
            parse: function (j, f) {
                const c = j.current, d = j.forecast.forecastday[0].day
                if (typeof c.temp_c !== "number") return null
                const days = j.forecast.forecastday.map(x => ({ date: x.date, hi: f ? x.day.maxtemp_f : x.day.maxtemp_c,
                    lo: f ? x.day.mintemp_f : x.day.mintemp_c, code: root.waToWmo(x.day.condition.code), rain: x.day.daily_chance_of_rain }))
                return { humidity: c.humidity, wind: f ? c.wind_mph : c.wind_kph, rain: days[0].rain,
                         sunrise: "", sunset: "", days: days,
                         temp: f ? c.temp_f : c.temp_c, feels: f ? c.feelslike_f : c.feelslike_c,
                         hi: f ? d.maxtemp_f : d.maxtemp_c, lo: f ? d.mintemp_f : d.mintemp_c,
                         code: root.waToWmo(c.condition.code), isDay: c.is_day === 1,
                         place: [j.location.name, j.location.region].filter(x => x).join(", ") }
            }
        }
    })
    readonly property string providerId: providers[Preferences.weatherProvider] ? Preferences.weatherProvider : "open-meteo"
    readonly property var provider: providers[providerId]
    readonly property bool needsKey: provider.needsKey
    readonly property string apiKey: needsKey ? (Preferences.weatherKeys[providerId] || "") : ""
    readonly property bool keyMissing: needsKey && apiKey === ""

    // ---- state ----------------------------------------------------------------------
    property real temp: NaN
    property real feels: NaN
    property real hi: NaN
    property real lo: NaN
    property int code: 0
    property real humidity: NaN         // %
    property real wind: NaN             // km/h (mph when fahrenheit)
    property real rain: -1              // today's chance of rain, % (-1 = unknown)
    property string sunrise: ""
    property string sunset: ""
    property var days: []               // [{ date "YYYY-MM-DD", hi, lo, code, rain }] today first, up to 7
    property var hours: []              // next 24 h [{ time, temp, code, isDay }] (Open-Meteo only)
    property bool isDay: true
    property bool ready: false          // true once a forecast has been received
    property string error: ""           // last problem worth telling the user (bad key, offline)
    property var updated: null          // Date of the last good forecast
    property int tick: 0                // bumps every 30 s so "updated 4 min ago" stays fresh

    property string parsedPlace: ""     // city from the weather service, when it gives one
    property string geoPlace: ""        // city from the IP lookup
    readonly property bool manual: Preferences.weatherLat !== 0 || Preferences.weatherLon !== 0
    property real autoLat: NaN
    property real autoLon: NaN
    readonly property real lat: manual ? Preferences.weatherLat : autoLat
    readonly property real lon: manual ? Preferences.weatherLon : autoLon
    readonly property bool located: !isNaN(lat) && !isNaN(lon)
    readonly property string place: parsedPlace !== "" ? parsedPlace
        : (manual ? lat.toFixed(2) + "\u00b0, " + lon.toFixed(2) + "\u00b0" : geoPlace)

    readonly property string tempText: isNaN(temp) ? "" : Math.round(temp) + "\u00b0"
    readonly property string feelsText: isNaN(feels) ? "" : Math.round(feels) + "\u00b0"
    readonly property string rangeText: isNaN(hi) ? "" : "H " + Math.round(hi) + "\u00b0  L " + Math.round(lo) + "\u00b0"
    readonly property string updatedText: {
        tick
        if (!updated) return ""
        const m = Math.floor((Date.now() - updated.getTime()) / 60000)
        return m < 1 ? "Updated just now" : "Updated " + m + " min ago"
    }

    // ---- what it looks like -----------------------------------------------------------
    readonly property string kind: {
        const c = code
        if (c === 0) return isDay ? "sun" : "moon"
        if (c <= 2) return "partly"
        if (c === 3) return "cloud"
        if (c === 45 || c === 48) return "fog"
        if (c === 65 || c === 82 || c === 67 || c === 57) return "pour"
        if (c >= 51 && c <= 64 || c === 66 || c === 80 || c === 81) return "rain"
        if (c >= 71 && c <= 77 || c === 85 || c === 86) return "snow"
        if (c >= 95) return "storm"
        return "cloud"
    }
    readonly property string icon: ({ sun: "󰖙", moon: "󰖔", partly: "󰖕", cloud: "󰖐", fog: "󰖑",
                                      rain: "󰖗", pour: "󰖖", snow: "󰖘", storm: "󰖓" })[kind]
    readonly property string description: {
        const d = isDay ? " day" : " night"
        switch (kind) {
        case "sun": return "Sunny day"
        case "moon": return "Clear night"
        case "partly": return "Partly cloudy" + d
        case "cloud": return "Cloudy" + d
        case "fog": return "Foggy" + d
        case "rain": return "Rainy" + d
        case "pour": return "Heavy rain"
        case "snow": return "Snowy" + d
        default: return "Thunderstorm"
        }
    }
    readonly property real tempC: isNaN(temp) ? 20 : (fahrenheit ? (temp - 32) * 5 / 9 : temp)
    readonly property string feelPhrase: {
        const t = tempC
        if (t >= 38) return "scorching hot"
        if (t >= 32) return "really hot"
        if (t >= 28) return "kind of hot"
        if (t >= 23) return "pleasantly warm"
        if (t >= 17) return "nice and mild"
        if (t >= 10) return "a bit chilly"
        if (t >= 2) return "cold"
        return "freezing"
    }
    readonly property string headline: description + ", " + feelPhrase

    // A small pun that changes every time the Weather tab opens (rollPun) or is tapped.
    property int punSeed: 0
    function rollPun() { punSeed = Math.floor(Math.random() * 100000) }
    readonly property var puns: ({
        sunHot: ["Sun's out and it means business. Stay hydrated.", "Hot enough to fry an egg on the pavement. Please don't.",
                 "You're basically a solar panel today.", "The sun is showing off again.", "It's a scorcher: shade is the new luxury."],
        sunNice: ["Sunny side up, the best way to start a day.", "No cloud in sight. Suspiciously good.", "You're looking sun-sational today.",
                  "Perfect weather for a walk, or at least a window seat.", "A bright day, and so are you."],
        sunCold: ["Sunny but chilly: all light, no warmth.", "The sun is out, but its heating is off.", "Bright and brisk. Bring a jacket, leave the sunglasses on."],
        moon: ["Clear skies tonight. The stars are on a roll.", "The moon's out, and so is the night owl in you.",
               "Plenty of stars up there, and none of them are clouded.", "A quiet night. The sky is doing its best."],
        partly: ["Partly cloudy: the sky can't make up its mind.", "A few clouds, just for texture.", "Sun and clouds are playing hide and seek.",
                 "Mostly fine, with a side of cloud."],
        cloud: ["Cloudy with a chance of staying inside.", "The sky is wearing a grey hoodie today.", "Overcast, but you're still the brightest thing around.",
                "Nothing to see up there, so look down at your screen instead."],
        fog: ["Mist-erious out there today.", "The world is in soft focus. Don't squint, just slow down.", "Can't see far today, so focus on what's near.",
              "Fog on the horizon, a clear head on the inside."],
        rain: ["Rain, rain, come again. The puddles are ready.", "Time to dance in it or stay cozy. Both are valid.",
               "It's raining. Bring an umbrella, or just commit to it.", "Showers of blessings, mostly water."],
        pour: ["It's pouring. A great day to stay in.", "Raining cats and dogs. Mind the poodles.", "The sky is emptying its inbox.",
               "Heavy rain: that's a lot of drops, take cover."],
        snow: ["Let it snow. You weren't going anywhere anyway.", "Snow joke, it's cold out there.", "Flurries outside, hot chocolate inside.",
               "Everything's prettier with a white coat."],
        storm: ["Thunder and lightning: nature's own light show, best watched from indoors.", "Stormy out. Stay cozy and don't be a bolt from the blue.",
                "A stormy one. The sky is making some noise."]
    })
    readonly property string pun: {
        let key = kind
        if (kind === "sun") key = tempC >= 31 ? "sunHot" : (tempC < 16 ? "sunCold" : "sunNice")
        const pool = puns[key] || puns.cloud
        return pool[punSeed % pool.length]
    }

    // Nerd-font glyph for any WMO code (used by the forecast strip)
    function iconFor(c, day) {
        let k = "cloud"
        if (c === 0) k = day === false ? "moon" : "sun"
        else if (c <= 2) k = "partly"
        else if (c === 45 || c === 48) k = "fog"
        else if (c === 65 || c === 82 || c === 67 || c === 57) k = "pour"
        else if (c >= 51 && c <= 64 || c === 66 || c === 80 || c === 81) k = "rain"
        else if (c >= 71 && c <= 77 || c === 85 || c === 86) k = "snow"
        else if (c >= 95) k = "storm"
        return ({ sun: "󰖙", moon: "󰖔", partly: "󰖕", cloud: "󰖐", fog: "󰖑", rain: "󰖗", pour: "󰖖", snow: "󰖘", storm: "󰖓" })[k]
    }
    readonly property string windUnit: fahrenheit ? "mph" : "km/h"

    // ---- condition-code translators ---------------------------------------------------
    // OpenWeatherMap condition id -> WMO-style code
    function owmToWmo(id) {
        if (id === 800) return 0
        if (id === 801 || id === 802) return 2
        if (id === 803 || id === 804) return 3
        if (id >= 200 && id < 300) return 95
        if (id >= 300 && id < 400) return 53
        if (id === 511) return 67
        if (id === 502 || id === 503 || id === 504 || id === 522) return 65
        if (id >= 500 && id < 600) return 61
        if (id >= 600 && id < 700) return 73
        if (id >= 700 && id < 800) return 45
        return 3
    }
    // WeatherAPI.com condition code -> WMO-style code
    function waToWmo(c) {
        if (c === 1000) return 0
        if (c === 1003) return 2
        if (c === 1006 || c === 1009) return 3
        if (c === 1030 || c === 1135 || c === 1147) return 45
        if ([1087, 1273, 1276, 1279, 1282].indexOf(c) >= 0) return 95
        if ([1192, 1195, 1243, 1246].indexOf(c) >= 0) return 65
        if (c === 1201) return 67
        if ([1063, 1150, 1153, 1168, 1171, 1180, 1183, 1186, 1189, 1198, 1240].indexOf(c) >= 0) return 61
        if ([1066, 1069, 1072, 1114, 1117, 1204, 1207, 1210, 1213, 1216, 1219, 1222, 1225, 1237, 1249, 1252, 1255, 1258, 1261, 1264].indexOf(c) >= 0) return 73
        return 3
    }

    // ---- fetching ---------------------------------------------------------------------
    function refresh() {
        if (!root.enabled) return
        if (root.keyMissing) {
            root.ready = false
            root.error = "Add your " + root.provider.name + " API key in Settings \u2192 Weather"
            return
        }
        if (!root.located) {
            if (!root.manual && !geo.running) geo.running = true
            return
        }
        if (fetch.running) return
        fetch.prov = root.providerId
        fetch.fahr = root.fahrenheit
        fetch.command = ["curl", "-s", "--max-time", "10", "-w", "\n%{http_code}",
                         root.provider.url(root.lat, root.lon, root.fahrenheit, root.apiKey)]
        fetch.running = true
    }
    function refreshIfStale() {
        if (!root.updated || Date.now() - root.updated.getTime() > 300000) root.refresh()
    }

    onEnabledChanged: refresh()
    onLocatedChanged: refresh()
    onFahrenheitChanged: { fetch.stale = true; refresh() }
    onLatChanged: if (root.manual) { fetch.stale = true; refresh() }
    onLonChanged: if (root.manual) { fetch.stale = true; refresh() }
    onProviderIdChanged: { root.ready = false; root.error = ""; root.parsedPlace = ""; fetch.stale = true; refresh() }
    onApiKeyChanged: { root.ready = false; root.error = ""; fetch.stale = true; refresh() }

    // Refresh every 15 min; retry every minute until the first forecast arrives.
    Timer { interval: 900000; running: root.enabled; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }
    Timer { interval: 60000; running: root.enabled && !root.ready; repeat: true; onTriggered: root.refresh() }
    Timer { interval: 30000; running: root.enabled; repeat: true; onTriggered: root.tick++ }

    Process {
        id: geo
        command: ["curl", "-sf", "--max-time", "8", "https://ipwho.is/?fields=success,latitude,longitude,city,region"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    if (j.success !== false && typeof j.latitude === "number" && typeof j.longitude === "number") {
                        root.geoPlace = [j.city, j.region].filter(x => x).join(", ")
                        root.autoLat = j.latitude
                        root.autoLon = j.longitude
                    }
                } catch (e) {}      // offline: the retry timer tries again
            }
        }
    }

    Process {
        id: fetch
        property bool stale: false
        property string prov: "open-meteo"
        property bool fahr: false
        stdout: StdioCollector {
            onStreamFinished: {
                // body, then curl's "\n<http status>" from -w
                const cut = text.lastIndexOf("\n")
                const status = parseInt(text.slice(cut + 1))
                const def = root.providers[fetch.prov]
                if (cut < 0 || isNaN(status)) { root.error = "No connection"; return }
                if ((status === 401 || status === 403) && def.needsKey) {
                    root.error = def.name + " rejected the key (new keys can take a while to activate)"
                    return
                }
                if (status !== 200) {
                    let why = ""
                    try { const e = JSON.parse(text.slice(0, cut)).error; why = e && e.message ? ": " + e.message : "" } catch (e) { }
                    root.error = "Weather service error (HTTP " + status + ")" + why
                    return
                }
                try {
                    const r = def.parse(JSON.parse(text.slice(0, cut)), fetch.fahr)
                    if (!r) { root.error = "Could not read the weather data"; return }
                    root.temp = r.temp
                    root.feels = r.feels
                    root.hi = r.hi
                    root.lo = r.lo
                    root.code = r.code
                    root.humidity = r.humidity !== undefined ? r.humidity : NaN
                    root.wind = r.wind !== undefined ? r.wind : NaN
                    root.rain = r.rain !== undefined ? r.rain : -1
                    root.sunrise = r.sunrise || ""
                    root.sunset = r.sunset || ""
                    root.days = r.days || []
                    root.hours = r.hours || []
                    root.isDay = r.isDay
                    root.parsedPlace = r.place
                    root.updated = new Date()
                    root.ready = true
                    root.error = ""
                } catch (e) {      // bad / empty response: keep the last good values, but say what went wrong
                    console.warn("Weather: could not read " + fetch.prov + " response: " + e)
                    if (!root.ready) root.error = "Could not read the weather data (" + e + ")"
                }
            }
        }
        onExited: if (stale) { stale = false; root.refresh() }
    }
}
