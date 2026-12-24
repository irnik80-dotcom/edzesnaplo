import Toybox.Lang;

module Util {
    function split(str, sep) {
        var out = [];
        var i = str.find(sep);
        while (i != null) {
            out.add(str.substring(0, i));
            str = str.substring(i + 1, str.length());
            i = str.find(sep);
        }
        out.add(str);
        return out;
    }

    function num(str, def) {
        var n = str.toNumber();
        return n == null ? def : n;
    }

    // 40.0 -> "40", 42.5 -> "42.5", 104.33 -> "104.33"
    function weight(w) {
        if (w == null) { return "--"; }
        var c = (w * 100 + 0.5).toNumber();
        var whole = (c / 100).toNumber();
        var frac = c % 100;
        if (frac == 0) { return whole.toString(); }
        if (frac % 10 == 0) { return whole.toString() + "." + (frac / 10).toNumber().toString(); }
        return whole.toString() + "." + frac.format("%02d");
    }

    // Rudas gyakorlatnál az egy oldalra teendő tárcsák, különben null
    function plates(e, weight) {
        if (weight == null || e.flag("b") || e.flag("m") || e.flag("a")) { return null; }
        if (e.name.find("rúddal") == null && e.name.find("Felhúzás") != 0 && e.name.find("Román felhúzás") == null) { return null; }
        var lb = e.unit.equals("lb");
        var side = (weight - (lb ? 45.0 : 20.0)) / 2.0;
        if (side < 0) { return null; }
        if (side == 0) { return "üres rúd"; }
        var sizes = lb ? [45.0, 35.0, 25.0, 10.0, 5.0, 2.5] : [25.0, 20.0, 15.0, 10.0, 5.0, 2.5, 1.25];
        var out = "";
        for (var i = 0; i < sizes.size(); i++) {
            while (side >= sizes[i] - 0.01) {
                out += (out.equals("") ? "" : "+") + Util.weight(sizes[i]);
                side -= sizes[i];
            }
        }
        if (side > 0.01) { out += " (+" + Util.weight(side) + ")"; }
        return "oldal: " + out;
    }

    function clock(sec) {
        return (sec / 60).toNumber().format("%d") + ":" + (sec % 60).format("%02d");
    }
}
