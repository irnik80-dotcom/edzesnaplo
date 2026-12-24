import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.ActivityRecording;
import Toybox.Math;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.Sensor;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

enum { ST_PAIR, ST_HOME, ST_READY, ST_COUNT, ST_CONFIRM, ST_REST, ST_ALLDONE, ST_SAVED }

// Egy gyakorlat a tervből
class Exercise {
    var id; var name; var sets; var warm; var w; var warmW; var unit; var rest; var min; var max; var flags;
    var done = 0;       // kész munkasorozatok
    var doneWarm = 0;
    var skipped = false;
    var alts = [];          // cserelehetőségek a naplóból: ["A", id, név, súly, bem. súly, egység, min, max, jelzők]
    var origin = null;      // cserénél az eredeti gyakorlat azonosítója

    function initialize(f) {
        id = f[1];
        name = f[2];
        sets = Util.num(f[3], 1);
        warm = Util.num(f[4], 0);
        w = f[5].toFloat();
        warmW = f[6].toFloat();
        unit = f[7];
        rest = Util.num(f[8], 90);
        min = Util.num(f[9], 0);
        max = Util.num(f[10], 0);
        flags = f[11];
    }

    function flag(c) { return flags.find(c) != null; }
    function warming() { return doneWarm < warm; }
    function finished() { return done >= sets; }
    function open() { return !skipped && !finished(); }
}

// Az edzés állapota. Minden sorozat után a tárhelyre is mentünk, így lemerülés után is folytatható.
class Workout {
    var state = ST_PAIR;
    var days = [];          // [[id, név, javasolt, [Exercise]]]
    var day = null;
    var ex = null;
    var reps = 0;
    var counted = 0;        // az óra által számolt ismétlés, 0 = nem sikerült
    var weight = null;
    var restEnd = 0;        // System.getTimer szerint
    var started = 0;        // unix mp
    var saved = 0;          // utoljára befejezett edzés sorozatai
    var counter = null;
    var sumMinutes = 0;     // az utoljára befejezett edzés összegzése
    var sumKg = 0;
    var sumHr = "";
    var sumEffect = "";     // edzéshatás (0-5)
    var hrv = null;         // pulzusvariabilitás pihenő alatt (RMSSD, ms)

    var _beats = [];        // az utolsó ütésközök (ms)
    var _hrvStart = null;   // a pihenő elején mért érték
    var _beatsOn = false;

    var _warned = false;    // a pihenő végi előjelzés megvolt
    var _still = 0;         // ennyi mp óta nem mozog a csukló

    var _zones = null;      // pulzuszónák a Garmin-profilból
    var _restLen = 0;       // a futó pihenő tervezett hossza (mp)
    var _restPeak = 0;      // a pihenő alatt mért legmagasabb pulzus, 0 = nincs korai jelzés

    var _rows = [];
    var _swaps = [];        // [miről, mire, sorozat, bemelegítő]
    var _setStart = 0;
    var _session = null;
    var _named = {};

    function initialize() {
        try { _zones = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_GENERIC); } catch (e) { }
        loadPlan();
        if (Application.Storage.getValue("key") != null) { state = ST_HOME; }
        resume();
    }

    // ---- terv ----
    function setPlan(text) {
        // egy tárolt érték mérete korlátos, ezért darabokban mentjük
        var n = 0;
        var i = 0;
        while (i < text.length()) {
            var to = i + 2500 < text.length() ? i + 2500 : text.length();
            Application.Storage.setValue("plan" + n, text.substring(i, to));
            i = to;
            n++;
        }
        Application.Storage.setValue("plans", n);
        if (day == null) { parse(text); }
    }

    function loadPlan() {
        var n = Application.Storage.getValue("plans");
        if (n == null) { return; }
        var text = "";
        for (var i = 0; i < n; i++) {
            var p = Application.Storage.getValue("plan" + i);
            if (p != null) { text += p; }
        }
        parse(text);
    }

    function parse(text) {
        days = [];
        var lines = Util.split(text, "^");
        for (var i = 0; i < lines.size(); i++) {
            var f = Util.split(lines[i], "~");
            if (f[0].equals("D") && f.size() >= 4) {
                days.add([f[1], f[2], f[3].equals("1"), []]);
            } else if (f[0].equals("E") && f.size() >= 12 && days.size() > 0) {
                days[days.size() - 1][3].add(new Exercise(f));
            } else if (f[0].equals("A") && f.size() >= 9 && days.size() > 0 && days[days.size() - 1][3].size() > 0) {
                var list = days[days.size() - 1][3];
                list[list.size() - 1].alts.add(f);
            }
        }
    }

    // A napló által javasolt nap. Amíg a napló nem vette át az utolsó edzést,
    // a régi javaslat maradna, ezért ilyenkor a következő nap jön.
    function suggested() {
        if (days.size() == 0) { return -1; }
        var last = Application.Storage.getValue("last");
        for (var i = 0; i < days.size(); i++) {
            if (days[i][2]) { return days[i][0].equals(last) ? (i + 1) % days.size() : i; }
        }
        return 0;
    }

    // ---- edzés ----
    function begin(index) {
        if (index < 0 || index >= days.size() || days[index][3].size() == 0) { return; }
        day = days[index];
        started = Time.now().value();
        _rows = [];
        _swaps = [];
        _named = {};
        startSession();
        choose(day[3][0]);
        persist();
        buzz(1);
    }

    function choose(e) {
        ex = e;
        weight = e.warming() ? e.warmW : e.w;
        state = ST_READY;
    }

    // Választás a listából; a futó pihenő közben megy tovább
    function pick(e) {
        var resting = state == ST_REST;
        e.skipped = false;
        choose(e);
        if (resting && restLeft() > 0) { state = ST_REST; }
        persist();
    }

    // A mostani gyakorlat kihagyása; a listából kiválasztva visszahozható
    function pass() {
        ex.skipped = true;
        persist();
        var next = nextExercise();
        if (next == null) { state = ST_ALLDONE; } else { choose(next); }
        buzz(1);
    }

    function changeWeight(sign) {
        if (ex.flag("b")) { return; }
        var w = weight == null ? 0.0 : weight;
        var step = ex.unit.equals("lb") ? 5.0 : ((sign > 0 ? w < 20.0 : w <= 20.0) ? 1.0 : 2.5);
        w += sign * step;
        weight = w < 0.0 ? 0.0 : w;
    }

    function startSet() {
        stopMotion();
        counter = new RepCounter();
        _still = 0;
        _setStart = System.getTimer();
        state = ST_COUNT;
        try {
            Sensor.registerSensorDataListener(method(:onMotion), {
                :period => 1,
                :accelerometer => { :enabled => true, :sampleRate => 25 }
            });
        } catch (e) {
            System.println("Nincs mozgasadat");
        }
        buzz(1);
    }

    function onMotion(data as Sensor.SensorData) as Void {
        var a = data.accelerometerData;
        if (state != ST_COUNT || counter == null || a == null) { return; }
        if (a.x == null || a.y == null || a.z == null) { return; }
        counter.feed(a.x, a.y, a.z);
        // legalább 3 ismétlés után 5 mp mozdulatlanság lezárja a sorozatot (tartásos gyakorlatnál nem)
        if (ex.flag("t") || counter.count < 3) { return; }
        _still = (still(a.x) && still(a.y) && still(a.z)) ? _still + 1 : 0;
        if (_still >= 5) { endSet(); }
    }

    function still(v as Array) as Boolean {
        if (v.size() == 0) { return false; }
        var lo = v[0] as Number;
        var hi = lo;
        for (var i = 1; i < v.size(); i++) {
            var x = v[i] as Number;
            if (x < lo) { lo = x; }
            if (x > hi) { hi = x; }
        }
        return hi - lo < 150;
    }

    function setSeconds() {
        return ((System.getTimer() - _setStart) / 1000).toNumber();
    }

    function startBeats() {
        _beats = [];
        _hrvStart = null;
        hrv = null;
        try {
            Sensor.registerSensorDataListener(method(:onBeats), {
                :period => 1,
                :heartBeatIntervals => { :enabled => true }
            });
            _beatsOn = true;
        } catch (e) {
            _beatsOn = false;
        }
    }

    function onBeats(data as Sensor.SensorData) as Void {
        var h = data.heartRateData;
        if (state != ST_REST || h == null) { return; }
        _beats.addAll(h.heartBeatIntervals);
        if (_beats.size() > 30) { _beats = _beats.slice(_beats.size() - 30, _beats.size()); }
        if (_beats.size() < 10) { return; }
        var sum = 0.0;
        for (var i = 1; i < _beats.size(); i++) {
            var d = (_beats[i] as Number) - (_beats[i - 1] as Number);
            sum += d * d;
        }
        hrv = Math.sqrt(sum / (_beats.size() - 1)).toNumber();
        if (_hrvStart == null) { _hrvStart = hrv; }
    }

    function stopMotion() {
        _beatsOn = false;
        Sensor.unregisterSensorDataListener();
    }

    // A sorozat vége: a számolt érték csak javaslat, a kérdő képernyőn javítható.
    function endSet() {
        stopMotion();
        counted = ex.flag("t") ? setSeconds() : counter.count;
        counter = null;
        reps = counted > 0 ? counted : ex.max;
        state = ST_CONFIRM;
        buzz(1);
    }

    function cancelSet() {
        stopMotion();
        counter = null;
        state = ST_READY;
    }

    function changeReps(sign) {
        reps += sign * (ex.flag("t") ? 5 : 1);
        if (reps < 0) { reps = 0; }
    }

    function confirmSet() {
        var warm = ex.warming();
        var name = _named.hasKey(ex.id) ? "" : ex.name;
        _named.put(ex.id, true);
        _rows.add(ex.id + "~" + name + "~" + (warm ? "1" : "0") + "~"
            + (ex.flag("b") || weight == null ? "" : Util.weight(weight)) + "~" + ex.unit + "~"
            + reps.toString() + "~" + Time.now().value().toString());
        if (warm) {
            ex.doneWarm++;
        } else {
            ex.done++;
            ex.w = weight;      // a következő sorozat ezzel a súllyal indul
        }
        restEnd = System.getTimer() + ex.rest * 1000;
        _restLen = ex.rest;
        _warned = false;
        var hr = heart();
        _restPeak = hr == null ? 0 : hr;
        persist();
        buzz(1);
        var next = ex.finished() ? nextExercise() : ex;
        if (next == null) {
            state = ST_ALLDONE;
            return;
        }
        var hadRest = ex.rest > 0;
        choose(next);
        if (hadRest) { state = ST_REST; }
    }

    // Foglalt a gép: a gyakorlat a sor végére kerül
    function later() {
        var list = day[3];
        var moved = ex;
        var at = list.indexOf(moved);
        list.remove(moved);
        list.add(moved);
        for (var i = 0; i < list.size(); i++) {
            var e = list[(at + i) % list.size()];
            if (e != moved && e.open()) {
                choose(e);
                break;
            }
        }
        persist();
        buzz(1);
    }

    // Csere a napló valamelyik alternatívájára; az eredeti a listából visszahozható
    function swap(index) {
        var from = ex;
        var line = from.alts[index];
        var to = find(line[1]);
        if (to == null) {
            var sets = from.sets - from.done;
            var warm = from.warm - from.doneWarm;
            _swaps.add([from.id, line[1], sets > 0 ? sets : 1, warm > 0 ? warm : 0]);
            to = insert(from, line, sets > 0 ? sets : 1, warm > 0 ? warm : 0);
        }
        if (!from.finished()) { from.skipped = true; }
        pick(to);
        buzz(1);
    }

    // Az alternatíva az eredeti mögé kerül a mai listában
    function insert(from, line, sets, warm) {
        var e = new Exercise(["E", line[1], line[2], sets.toString(), warm.toString(), line[3], line[4], line[5],
            from.rest.toString(), line[6], line[7], line[8]]);
        e.alts = from.alts;
        e.origin = from.id;
        var list = day[3];
        var at = list.indexOf(from) + 1;
        var out = list.slice(0, at);
        out.add(e);
        out.addAll(list.slice(at, list.size()));
        day[3] = out;
        return e;
    }

    // A mostani utáni első befejezetlen gyakorlat, körbeérve
    function nextExercise() {
        var list = day[3];
        var at = list.indexOf(ex);
        for (var i = 1; i <= list.size(); i++) {
            var e = list[(at + i) % list.size()];
            if (e.open()) { return e; }
        }
        return null;
    }

    function undo() {
        if (_rows.size() == 0) { return; }
        var f = Util.split(_rows[_rows.size() - 1], "~");
        _rows = _rows.slice(0, _rows.size() - 1);
        if (!f[1].equals("")) { _named.remove(f[0]); }
        var e = find(f[0]);
        if (e != null) {
            if (f[2].equals("1")) { e.doneWarm--; } else { e.done--; }
            e.skipped = false;
            choose(e);
            if (!f[3].equals("")) { weight = f[3].toFloat(); }
        }
        persist();
    }

    function find(id) {
        for (var i = 0; i < day[3].size(); i++) {
            if (day[3][i].id.equals(id)) { return day[3][i]; }
        }
        return null;
    }

    function setCount() { return _rows.size(); }

    function restLeft() {
        var ms = restEnd - System.getTimer();
        return ms <= 0 ? 0 : ((ms + 999) / 1000).toNumber();
    }

    function addRest() {
        restEnd += 15000;
        _warned = false;
        _restPeak = 0;      // aki több pihenőt kér, annak ne szóljon előbb
    }

    // Másodpercenként hívja a nézet
    function tick() {
        if (state == ST_REST && !_beatsOn) { startBeats(); }
        if (state != ST_REST && state != ST_COUNT && _beatsOn) { stopMotion(); }
        if (state == ST_REST && !_warned && _restLen > 5 && restLeft() > 0 && restLeft() <= 3) {
            _warned = true;
            buzz(1);
        }
        if (state == ST_REST && (restLeft() == 0 || recovered())) {
            state = ST_READY;
            buzz(3);
            try { Attention.backlight(true); } catch (e) { }
        }
    }

    // 0 = az 1. zóna alatt vagy ismeretlen, különben 1-5
    function zone(hr) {
        if (_zones == null || _zones.size() < 6 || hr == null || hr < _zones[0]) { return 0; }
        for (var i = 1; i < 5; i++) {
            if (hr <= _zones[i]) { return i; }
        }
        return 5;
    }

    // Korai jelzés: a pulzus az 1. zóna fölött volt, már visszaesett oda, és letelt a pihenő fele
    function recovered() {
        if (_restPeak == 0 || _zones == null || _zones.size() < 6) { return false; }
        var hr = heart();
        if (hr == null) { return false; }
        if (hr > _restPeak) { _restPeak = hr; }
        // ha van ütésköz-adat, a variabilitás se legyen alacsonyabb a pihenő elejinél
        if (hrv != null && _hrvStart != null && hrv < _hrvStart) { return false; }
        return _restPeak >= _zones[1] + 5 && hr <= _zones[1] && restLeft() * 2 <= _restLen;
    }

    function elapsed() {
        return Time.now().value() - started;
    }

    // Megemelt összsúly kg-ban: bemelegítő, testsúlyos, rásegítéses és időre végzett sorozat nélkül
    function volume() {
        var total = 0.0;
        for (var i = 0; i < _rows.size(); i++) {
            var f = Util.split(_rows[i], "~");
            var e = find(f[0]);
            if (e == null || f[2].equals("1") || f[3].equals("") || e.flag("a") || e.flag("t")) { continue; }
            var kg = f[3].toFloat() * Util.num(f[5], 0);
            if (f[4].equals("lb")) { kg *= 0.4536; }
            if (e.flag("m")) { kg *= 2; }
            total += kg;
        }
        return (total + 0.5).toNumber();
    }

    // ---- vége ----
    // Visszaadja: [azonosító, feltöltendő szöveg], vagy null, ha nem volt sorozat
    function finish() {
        stopMotion();
        var avg = "";
        var max = "";
        var kcal = "";
        var effect = "";
        var info = Activity.getActivityInfo();
        if (info != null) {
            if (info.averageHeartRate != null) { avg = info.averageHeartRate.toString(); }
            if (info.maxHeartRate != null) { max = info.maxHeartRate.toString(); }
            if (info.calories != null) { kcal = info.calories.toString(); }
            if (info has :trainingEffect && info.trainingEffect != null) { effect = info.trainingEffect.format("%.1f"); }
        }
        stopSession(_rows.size() > 0);
        var out = null;
        if (_rows.size() > 0) {
            // ha később (akár másnap) zárják le, az utolsó sorozat a vége
            var end = Time.now().value();
            var f = Util.split(_rows[_rows.size() - 1], "~");
            var last = Util.num(f[6], end);
            if (end - last > 3600) { end = last; }
            Application.Storage.setValue("last", day[0]);
            var text = day[0] + "~" + started.toString() + "~" + end.toString()
                + "~" + avg + "~" + max + "~" + kcal + "~" + day[1];
            for (var i = 0; i < _rows.size(); i++) { text += "^" + _rows[i]; }
            out = [started.toString(), text];
        }
        saved = _rows.size();
        if (out != null) {
            var stop = Time.now().value();
            var lastSet = Util.num(Util.split(_rows[_rows.size() - 1], "~")[6], stop);
            if (stop - lastSet > 3600) { stop = lastSet; }
            sumMinutes = ((stop - started) / 60).toNumber();
            sumKg = volume();
            sumHr = avg;
            sumEffect = effect;
        }
        clear();
        state = out == null ? ST_HOME : ST_SAVED;
        return out;
    }

    function discard() {
        stopMotion();
        stopSession(false);
        clear();
        state = ST_HOME;
    }

    function clear() {
        day = null;
        ex = null;
        counter = null;
        _rows = [];
        _swaps = [];
        _named = {};
        Application.Storage.deleteValue("live");
        loadPlan();     // tiszta számlálók, és az edzés közben érkezett friss terv
    }

    // ---- mentés, folytatás ----
    function persist() {
        var passed = [];
        for (var i = 0; i < day[3].size(); i++) {
            if (day[3][i].skipped) { passed.add(day[3][i].id); }
        }
        var order = [];
        for (var i = 0; i < day[3].size(); i++) { order.add(day[3][i].id); }
        Application.Storage.setValue("live", [day[0], started, _rows, passed, _swaps, order]);
    }

    function resume() {
        var live = Application.Storage.getValue("live") as Array?;
        if (live == null || state != ST_HOME) { return; }
        for (var i = 0; i < days.size(); i++) {
            if (days[i][0].equals(live[0])) { day = days[i]; }
        }
        if (day == null || day[3].size() == 0) {
            day = null;
            return;
        }
        started = live[1];
        _rows = live[2] as Array;
        if (live.size() > 5) { restore(live[4] as Array, live[5] as Array); }
        ex = day[3][0];
        for (var i = 0; i < _rows.size(); i++) {
            var f = Util.split(_rows[i], "~");
            _named.put(f[0], true);
            var e = find(f[0]);
            if (e == null) { continue; }
            if (f[2].equals("1")) {
                e.doneWarm++;
            } else {
                e.done++;
                if (!f[3].equals("")) { e.w = f[3].toFloat(); }
            }
            ex = e;
        }
        if (live.size() > 3) {
            var passed = live[3] as Array;
            for (var i = 0; i < passed.size(); i++) {
                var e = find(passed[i]);
                if (e != null) { e.skipped = true; }
            }
        }
        startSession();
        var next = ex.open() ? ex : nextExercise();
        if (next == null) { state = ST_ALLDONE; } else { choose(next); }
    }

    // Újraindítás után: a cserék és a sorrend visszaállítása
    function restore(swaps as Array, order as Array) as Void {
        _swaps = swaps;
        for (var i = 0; i < swaps.size(); i++) {
            var s = swaps[i] as Array;
            var from = find(s[0]);
            if (from == null) { continue; }
            for (var j = 0; j < from.alts.size(); j++) {
                if (from.alts[j][1].equals(s[1])) {
                    insert(from, from.alts[j], s[2], s[3]);
                    break;
                }
            }
        }
        var sorted = [];
        for (var i = 0; i < order.size(); i++) {
            var e = find(order[i]);
            if (e != null) { sorted.add(e); }
        }
        if (sorted.size() == day[3].size()) { day[3] = sorted; }
        ex = day[3][0];
    }

    // ---- Garmin tevékenység: ettől fut tovább az app, és méri a pulzust, kalóriát ----
    function startSession() {
        try {
            Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
            _session = ActivityRecording.createSession({
                :name => "Edzésnapló",
                :sport => Activity.SPORT_TRAINING,
                :subSport => Activity.SUB_SPORT_STRENGTH_TRAINING
            });
            _session.start();
        } catch (e) {
            _session = null;
        }
    }

    function stopSession(keep) {
        if (_session == null) { return; }
        if (_session.isRecording()) { _session.stop(); }
        if (keep) { _session.save(); } else { _session.discard(); }
        _session = null;
    }

    function heart() {
        var info = Activity.getActivityInfo();
        return info == null ? null : info.currentHeartRate;
    }

    // A legfrissebb Body Battery és stressz érték (0-100), vagy null, ha az óra nem adja
    function bodyBattery() {
        try { return latest(SensorHistory.getBodyBatteryHistory({ :period => 5 })); } catch (e) { return null; }
    }

    function stress() {
        try { return latest(SensorHistory.getStressHistory({ :period => 5 })); } catch (e) { return null; }
    }

    function oxygen() {
        try { return latest(SensorHistory.getOxygenSaturationHistory({ :period => 5 })); } catch (e) { return null; }
    }

    // Ennyi órát kér még az óra a regenerálódásra
    function recoveryHours() {
        var info = ActivityMonitor.getInfo();
        return info has :timeToRecovery ? info.timeToRecovery : null;
    }

    function respiration() {
        var info = ActivityMonitor.getInfo();
        return info has :respirationRate ? info.respirationRate : null;
    }

    function restingHr() {
        var p = UserProfile.getProfile();
        return p has :restingHeartRate ? p.restingHeartRate : null;
    }

    function usualRestingHr() {
        var p = UserProfile.getProfile();
        return p has :averageRestingHeartRate ? p.averageRestingHeartRate : null;
    }

    function latest(history as SensorHistory.SensorHistoryIterator) as Number? {
        var s = history.next();
        while (s != null) {
            var value = s.data;
            if (value != null) { return value.toNumber(); }
            s = history.next();
        }
        return null;
    }

    function shutdown() {
        if (state == ST_COUNT) { stopMotion(); }
        stopSession(_rows.size() > 0);
    }

    function buzz(times) {
        if (!(Attention has :vibrate)) { return; }
        var p = [];
        for (var i = 0; i < times; i++) {
            p.add(new Attention.VibeProfile(75, 250));
            p.add(new Attention.VibeProfile(0, 150));
        }
        Attention.vibrate(p);
    }
}
