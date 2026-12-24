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

    function clock(sec) {
        return (sec / 60).toNumber().format("%d") + ":" + (sec % 60).format("%02d");
    }
}
