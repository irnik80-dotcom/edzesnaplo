import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

class MainView extends WatchUi.View {
    const MID = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    const ACCENT = 0x9FB4F0;
    const GO = 0x3FBF7F;
    const GRAY = 0xAAAAAA;

    var code = "";          // párosító kód, ahogy beírják
    var _w;
    var _sync;
    var _timer;
    var _hits = [];         // [x, y, szélesség, magasság, művelet, érték]
    var _dc = null;
    var _first = true;
    var _ticks = 0;

    function initialize(workout, sync) {
        View.initialize();
        _w = workout;
        _sync = sync;
        _timer = new Timer.Timer();
    }

    function onShow() {
        // menü alatt is megy tovább, hogy a pihenő vége akkor is jelezzen
        if (_first) {
            _first = false;
            _timer.start(method(:onTimer), 1000, true);
            _sync.refresh();
        }
    }

    function onTimer() {
        _w.tick();
        _ticks++;
        // amíg van feltöltetlen edzés, percenként újrapróbálja
        if (_ticks % 60 == 0 && _sync.pending().size() > 0) { _sync.flush(); }
        WatchUi.requestUpdate();
    }

    function hit(x, y) {
        for (var i = 0; i < _hits.size(); i++) {
            var h = _hits[i];
            if (x >= h[0] && x <= h[0] + h[2] && y >= h[1] && y <= h[1] + h[3]) { return h; }
        }
        return null;
    }

    function onUpdate(dc) {
        _dc = dc;
        _hits = [];
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (_w.state == ST_PAIR) { drawPair(); }
        else if (_w.state == ST_HOME) { drawHome(); }
        else if (_w.state == ST_READY) { drawReady(); }
        else if (_w.state == ST_COUNT) { drawCount(); }
        else if (_w.state == ST_CONFIRM) { drawConfirm(); }
        else if (_w.state == ST_REST) { drawRest(); }
        else if (_w.state == ST_ALLDONE) { drawAllDone(); }
        else { drawSaved(); }
        _dc = null;
    }

    // ---- rajzelemek (a méretek a kijelző arányában) ----
    function px(v) { return (_dc.getWidth() * v).toNumber(); }

    function text(y, font, color, str) {
        _dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        _dc.drawText(px(0.5), px(y), font, str, MID);
    }

    // Több sorba tördelt, középre igazított szöveg
    function block(y, w, h, font, color, str) {
        var fit = Graphics.fitTextToArea(str, font, px(w), px(h), true);
        _dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        _dc.drawText(px(0.5), px(y), font, fit == null ? str : fit, MID);
    }

    function button(x, y, w, h, color, label, action) {
        _dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        _dc.fillRoundedRectangle(px(x), px(y), px(w), px(h), px(h / 2));
        _dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        _dc.drawText(px(x + w / 2), px(y + h / 2), Graphics.FONT_TINY, label, MID);
        _hits.add([px(x), px(y - 0.02), px(w), px(h + 0.05), action, null]);
    }

    // Kör alakú mínusz vagy plusz; a kitapintható terület nagyobb a rajznál
    function stepper(x, y, r, plus, action) {
        _dc.setColor(0x3A4258, Graphics.COLOR_TRANSPARENT);
        _dc.fillCircle(px(x), px(y), px(r));
        _dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var a = px(r * 0.5);
        var t = px(0.012);
        _dc.fillRectangle(px(x) - a, px(y) - t, 2 * a, 2 * t);
        if (plus) { _dc.fillRectangle(px(x) - t, px(y) - a, 2 * t, 2 * a); }
        _hits.add([px(x - r - 0.04), px(y - r - 0.04), px(2 * r + 0.08), px(2 * r + 0.08), action, plus ? 1 : -1]);
    }

    function heartLine(y, extra) {
        var hr = _w.heart();
        var z = _w.zone(hr);
        var colors = [GRAY, GRAY, ACCENT, GO, Graphics.COLOR_ORANGE, Graphics.COLOR_RED];
        var label = z == 0 ? "" : "  Z" + z;
        text(y, Graphics.FONT_XTINY, colors[z], (hr == null ? "--" : hr.toString()) + " bpm" + label + extra);
    }

    function load(e, w) {
        if (e.flag("b")) { return "testsúly"; }
        var s = Util.weight(w) + " " + e.unit;
        if (e.flag("m")) { s = "2x " + s; }
        if (e.flag("p")) { s = "+" + s; }
        if (e.flag("a")) { s = "-" + s; }
        return s;
    }

    function target(e) {
        if (e.max == 0) { return ""; }
        var s = e.min == e.max ? e.max.toString() : e.min.toString() + "-" + e.max.toString();
        return s + (e.flag("t") ? " mp" : " ism.");
    }

    // ---- képernyők ----
    function drawPair() {
        // hiba vagy állapot a cím helyén, mert alul a kerek kijelző levágná
        var msg = _sync.message;
        text(0.12, Graphics.FONT_XTINY, msg.equals("") ? GRAY : Graphics.COLOR_YELLOW,
            msg.equals("") ? "Kód a naplóból" : msg);
        var shown = code;
        while (shown.length() < 8) { shown += "_"; }
        text(0.21, Graphics.FONT_SMALL, ACCENT, shown.substring(0, 4) + " " + shown.substring(4, 8));
        for (var i = 0; i < 12; i++) {
            if (i == 9) { continue; }
            var x = 0.27 + 0.23 * (i % 3);
            var y = 0.36 + 0.15 * (i / 3).toNumber();
            var label = i == 11 ? "<" : (i == 10 ? "0" : (i + 1).toString());
            _dc.setColor(0x2A3040, Graphics.COLOR_TRANSPARENT);
            _dc.fillRoundedRectangle(px(x - 0.105), px(y - 0.065), px(0.21), px(0.13), px(0.04));
            _dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            _dc.drawText(px(x), px(y), Graphics.FONT_SMALL, label, MID);
            _hits.add([px(x - 0.115), px(y - 0.075), px(0.23), px(0.15), :digit, label]);
        }
    }

    function drawHome() {
        var i = _w.suggested();
        drawReadiness();
        _hits.add([px(0.15), 0, px(0.7), px(0.21), :status, null]);
        if (i < 0) {
            block(0.45, 0.8, 0.4, Graphics.FONT_TINY, Graphics.COLOR_WHITE, "Még nincs letöltött terv");
            button(0.27, 0.68, 0.46, 0.14, GO, "Frissítés", :refresh);
        } else {
            var wait = _w.recoveryHours();
            var rest = wait != null && wait > 0;
            text(0.27, Graphics.FONT_XTINY, rest ? Graphics.COLOR_ORANGE : GRAY, rest ? "Még " + wait + " óra pihenő" : "Következő");
            block(0.41, 0.84, 0.2, Graphics.FONT_MEDIUM, Graphics.COLOR_WHITE, _w.days[i][1]);
            text(0.53, Graphics.FONT_XTINY, GRAY, _w.days[i][3].size().toString() + " gyakorlat");
            button(0.27, 0.60, 0.46, 0.14, GO, "Indítás", :begin);
            button(0.32, 0.78, 0.36, 0.11, ACCENT, "Más nap", :days);
        }
        var wait = _sync.pending().size();
        var msg = wait > 0 ? wait.toString() + " edzés feltöltésre vár" : _sync.message;
        text(0.94, Graphics.FONT_XTINY, GRAY, msg);
    }

    // Edzés előtti állapot a cím helyén; ha nincs adat, marad az app neve
    function drawReadiness() {
        var bb = _w.bodyBattery();
        var st = _w.stress();
        if (bb == null && st == null) {
            text(0.14, Graphics.FONT_XTINY, ACCENT, "Edzésnapló");
            return;
        }
        var color = bb == null ? ACCENT : (bb >= 50 ? GO : (bb >= 25 ? Graphics.COLOR_ORANGE : Graphics.COLOR_RED));
        var parts = bb == null ? "" : "Energia " + bb;
        if (st != null) { parts += (bb == null ? "" : "  ") + "Stressz " + st; }
        text(0.14, Graphics.FONT_XTINY, color, parts);
    }

    function drawReady() {
        var e = _w.ex;
        // lista jel: ide koppintva másik gyakorlat választható
        _dc.setColor(ACCENT, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 3; i++) { _dc.fillRectangle(px(0.465), px(0.05 + 0.02 * i), px(0.07), px(0.008)); }
        block(0.225, 0.66, 0.21, Graphics.FONT_TINY, Graphics.COLOR_WHITE, e.name);
        _hits.add([px(0.1), 0, px(0.8), px(0.33), :list, null]);
        var line = e.warming()
            ? "Bemelegítő " + (e.doneWarm + 1).toString() + "/" + e.warm.toString()
            : (e.done + 1).toString() + "/" + e.sets.toString() + ". sorozat";
        text(0.375, Graphics.FONT_XTINY, ACCENT, line + "  " + target(e));
        text(0.525, Graphics.FONT_MEDIUM, Graphics.COLOR_WHITE, load(e, _w.weight));
        if (!e.flag("b")) {
            stepper(0.12, 0.525, 0.08, false, :weight);
            stepper(0.88, 0.525, 0.08, true, :weight);
        }
        var hint = e.flag("s") ? "oldalanként" : (e.flag("a") ? "rásegítés" : (e.flag("p") ? "plusz súly" : ""));
        var plates = Util.plates(e, _w.weight);
        text(0.64, Graphics.FONT_XTINY, GRAY, plates == null ? hint : plates);
        button(0.17, 0.73, 0.27, 0.15, ACCENT, "Ma nem", :pass);
        button(0.47, 0.73, 0.36, 0.15, GO, "Kezdés", :start);
    }

    function drawCount() {
        var e = _w.ex;
        block(0.18, 0.62, 0.17, Graphics.FONT_XTINY, GRAY, e.name);
        var n = _w.counter == null ? 0 : _w.counter.count;
        var big = e.flag("t") ? _w.setSeconds().toString() : (n > 0 ? n.toString() : "--");
        text(0.43, Graphics.FONT_NUMBER_HOT, Graphics.COLOR_WHITE, big);
        text(0.59, Graphics.FONT_XTINY, ACCENT, "cél: " + target(e));
        heartLine(0.67, "   " + Util.clock(_w.setSeconds()));
        button(0.27, 0.75, 0.46, 0.15, GO, "Kész", :end);
    }

    function drawConfirm() {
        var e = _w.ex;
        text(0.16, Graphics.FONT_TINY, Graphics.COLOR_WHITE, "Jó a szám?");
        text(0.27, Graphics.FONT_XTINY, _w.counted > 0 ? GRAY : Graphics.COLOR_YELLOW,
            e.flag("t") ? "másodperc" : (_w.counted > 0 ? "számolt ismétlés" : "nem tudtam számolni"));
        text(0.475, Graphics.FONT_NUMBER_HOT, Graphics.COLOR_WHITE, _w.reps.toString());
        stepper(0.16, 0.475, 0.11, false, :reps);
        stepper(0.84, 0.475, 0.11, true, :reps);
        text(0.665, Graphics.FONT_XTINY, GRAY, load(e, _w.weight));
        button(0.27, 0.74, 0.46, 0.16, GO, "OK", :confirm);
    }

    function drawRest() {
        text(0.12, Graphics.FONT_XTINY, ACCENT, "Pihenő   " + Util.clock(_w.elapsed()));
        text(0.29, Graphics.FONT_NUMBER_MEDIUM, Graphics.COLOR_WHITE, Util.clock(_w.restLeft()));
        heartLine(0.43, _w.hrv == null ? "" : "   HRV " + _w.hrv);
        var e = _w.ex;
        block(0.555, 0.86, 0.17, Graphics.FONT_XTINY, Graphics.COLOR_WHITE, e.name);
        text(0.67, Graphics.FONT_XTINY, GRAY, load(e, _w.weight) + "  " + target(e));
        button(0.17, 0.74, 0.27, 0.14, ACCENT, "+15", :more);
        button(0.47, 0.74, 0.36, 0.14, GO, "Tovább", :skip);
    }

    function drawAllDone() {
        block(0.32, 0.8, 0.3, Graphics.FONT_MEDIUM, Graphics.COLOR_WHITE, "Minden megvan!");
        text(0.48, Graphics.FONT_XTINY, GRAY, _w.setCount().toString() + " sorozat");
        button(0.23, 0.58, 0.54, 0.15, GO, "Befejezés", :finish);
        button(0.30, 0.78, 0.40, 0.11, ACCENT, "Még egy", :list);
    }

    function drawSaved() {
        text(0.17, Graphics.FONT_MEDIUM, Graphics.COLOR_WHITE, "Szép munka!");
        text(0.32, Graphics.FONT_XTINY, Graphics.COLOR_WHITE, _w.saved.toString() + " sorozat, " + _w.sumMinutes + " perc");
        text(0.43, Graphics.FONT_XTINY, GRAY, _w.sumKg > 0 ? _w.sumKg + " kg összesen" : "");
        var line = _w.sumHr.equals("") ? "" : "pulzus " + _w.sumHr;
        if (!_w.sumEffect.equals("")) { line += "   hatás " + _w.sumEffect; }
        text(0.53, Graphics.FONT_XTINY, GRAY, line);
        block(0.64, 0.84, 0.14, Graphics.FONT_XTINY, ACCENT, _sync.message);
        button(0.30, 0.75, 0.40, 0.14, GO, "Rendben", :home);
    }
}
