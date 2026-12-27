pragma Singleton
import QtQuick

QtObject {
    id: theme

    property bool dark: true

    // Obsidian-slate dark palette (default) + crisp light counterpart.
    readonly property color bg:           dark ? "#0d1117" : "#f3f5f8"
    readonly property color sidebar:      dark ? "#0f141b" : "#ffffff"
    readonly property color surface:      dark ? "#161b22" : "#ffffff"
    readonly property color surfaceAlt:   dark ? "#21262d" : "#eaeef2"
    readonly property color surfaceHover: dark ? "#2a313a" : "#dfe5ec"
    readonly property color border:       dark ? "#30363d" : "#d0d7de"
    readonly property color borderSubtle: dark ? "#242a32" : "#e5e9ef"

    readonly property color text:         dark ? "#e6edf3" : "#1f2328"
    readonly property color textDim:      dark ? "#8b949e" : "#59636e"
    readonly property color textMuted:    dark ? "#6e7681" : "#6e7781"

    // Primary emerald accent.
    readonly property color accent:       dark ? "#3fb950" : "#1f883d"
    readonly property color accentSoft:   dark ? "#173322" : "#dafbe1"

    // Semantic mode accents (Coding / Gaming / Night).
    readonly property color accentBlue:       dark ? "#58a6ff" : "#0969da"
    readonly property color accentBlueSoft:   dark ? "#13263d" : "#ddf4ff"
    readonly property color accentCoral:      dark ? "#f78166" : "#cf4b2d"
    readonly property color accentCoralSoft:  dark ? "#381f1a" : "#ffebe6"
    readonly property color accentViolet:     dark ? "#a371f7" : "#8250df"
    readonly property color accentVioletSoft: dark ? "#251a3b" : "#fbefff"

    readonly property color warn:         dark ? "#d29922" : "#9a6700"
    readonly property color warnSoft:     dark ? "#332610" : "#fff8c5"
    readonly property color danger:       dark ? "#f85149" : "#cf222e"
    readonly property color dangerSoft:   dark ? "#3a1b1d" : "#ffebe9"

    readonly property int radius: 12
    readonly property int radiusSmall: 8
    readonly property int radiusPill: 999
    readonly property int pad: 16
    readonly property int gap: 12

    readonly property int fontTiny: 11
    readonly property int fontSmall: 12
    readonly property int fontBase: 13
    readonly property int fontTitle: 15
    readonly property int fontHeading: 18
    readonly property int fontStat: 26
    readonly property int fontHuge: 32

    function formatDuration(minutes) {
        var total = Math.max(0, Math.round(minutes))
        var h = Math.floor(total / 60)
        var m = total % 60
        if (h === 0) return m + "m"
        if (m === 0) return h + "h"
        return h + "h " + m + "m"
    }

    function formatTimer(seconds) {
        var s = Math.max(0, Math.round(seconds))
        var h = Math.floor(s / 3600)
        var m = Math.floor((s % 3600) / 60)
        var r = s % 60
        var mm = (m < 10 ? "0" : "") + m
        var ss = (r < 10 ? "0" : "") + r
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss)
    }
}
