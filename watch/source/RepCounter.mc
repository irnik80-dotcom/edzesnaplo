import Toybox.Lang;
import Toybox.Math;

// Ismétlésszámláló a csukló gyorsulásából.
// Minden tengelyt több érzékenységgel figyel: megkeresi a fordulópontokat (csúcs és völgy),
// majd a leghosszabb egyenletes szakaszt választja. Így a rúd megfogása és elengedése kiesik.
// Nem tárol nyers adatot, ezért hosszú sorozatnál sem fogy el a memória.
class Turns {
    var th;             // legkisebb kilengés (mg), ami fordulónak számít
    var hiT = [];       // csúcsok ideje (minta sorszáma)
    var hiA = [];       // a csúcsig megtett kilengés
    var hiB = [];       // a csúcs utáni kilengés
    var loT = [];
    var loA = [];
    var loB = [];
    var dir = 0;        // 1: emelkedik, -1: süllyed, 0: még nem tudni
    var top = 0.0;
    var topT = 0;
    var bot = 0.0;
    var botT = 0;
    var fresh = true;

    function initialize(limit) {
        th = limit;
    }

    function push(v, t) {
        if (fresh) {
            fresh = false;
            top = v; bot = v; topT = t; botT = t;
            return;
        }
        if (dir >= 0 && v > top) { top = v; topT = t; }
        if (dir <= 0 && v < bot) { bot = v; botT = t; }
        if (dir >= 0 && top - v > th) {
            if (hiT.size() < 150) { hiT.add(topT); hiA.add(top - bot); hiB.add(null); }
            if (loB.size() > 0) { loB[loB.size() - 1] = top - bot; }
            dir = -1;
            bot = v; botT = t;
        } else if (dir <= 0 && v - bot > th) {
            if (loT.size() < 150) { loT.add(botT); loA.add(top - bot); loB.add(null); }
            if (hiB.size() > 0) { hiB[hiB.size() - 1] = top - bot; }
            dir = 1;
            top = v; topT = t;
        }
    }
}

class RepCounter {
    const RATE = 25;            // minta/mp az érzékelőtől
    const GROUP = 3;            // ennyit átlagolunk össze
    const HZ = 8.3333;          // az átlagolt minták gyakorisága
    const SAME = 0.6;           // ennyire kell hasonlítania két kilengésnek
    const LIMITS = [50.0, 90.0, 160.0, 280.0, 500.0];

    var count = 0;              // a legutóbbi becslés, 0 = nincs egyenletes mozgás

    var _turns = [];
    var _sum = [0.0, 0.0, 0.0];
    var _ema = [0.0, 0.0, 0.0];
    var _n = 0;
    var _t = 0;
    var _bestScore = 0.0;

    function initialize() {
        for (var a = 0; a < 3; a++) {
            for (var i = 0; i < LIMITS.size(); i++) { _turns.add(new Turns(LIMITS[i])); }
        }
    }

    function feed(xs, ys, zs) {
        var len = xs.size();
        for (var i = 0; i < len; i++) {
            _sum[0] += xs[i];
            _sum[1] += ys[i];
            _sum[2] += zs[i];
            _n++;
            if (_n == GROUP) { step(); }
        }
        estimate();
    }

    function step() {
        for (var a = 0; a < 3; a++) {
            var v = _sum[a] / 3.0;
            _ema[a] = _t == 0 ? v : _ema[a] * 0.5 + v * 0.5;
            _sum[a] = 0.0;
            for (var i = 0; i < LIMITS.size(); i++) {
                _turns[a * LIMITS.size() + i].push(_ema[a], _t);
            }
        }
        _n = 0;
        _t++;
    }

    function estimate() {
        count = 0;
        _bestScore = 0.0;
        for (var k = 0; k < _turns.size(); k++) {
            scan(_turns[k].hiT, _turns[k].hiA, _turns[k].hiB);
            scan(_turns[k].loT, _turns[k].loA, _turns[k].loB);
        }
        return count;
    }

    // Egyenletes szakaszok: hasonló időköz (0,9-9 mp) és hasonló kilengés.
    // Egy ismétlésnél az oda- és a visszaút is hasonló méretű. A megfogásnál és az
    // elengedésnél csak az egyik, ezért azok nem számítanak bele.
    function scan(times, ins, outs) {
        var n = 0;
        var gap = 0.0;
        var amp = 0.0;
        var dev = 0.0;
        var prev = 0;
        for (var i = 0; i < times.size(); i++) {
            var a = ins[i];
            var b = outs[i] == null ? a : outs[i];
            var lo = a < b ? a : b;
            var hi = a < b ? b : a;
            var mean = (a + b) / 2.0;
            var g = (times[i] - prev).toFloat();
            var whole = lo > SAME * hi;
            var ok = n > 0 && whole && g >= 0.9 * HZ && g <= 9.0 * HZ && mean > SAME * amp && mean * SAME < amp;
            if (ok && n > 1) { ok = g > 0.55 * gap && g < 1.7 * gap; }
            if (!ok) {
                rate(n, gap, amp, dev);
                n = whole ? 1 : 0;
                amp = mean;
                gap = 0.0;
                dev = 0.0;
            } else {
                if (n == 1) { gap = g; }
                dev += (g - gap).abs() / gap;
                gap += (g - gap) / n;
                n++;
                amp += (mean - amp) / n;
            }
            prev = times[i];
        }
        rate(n, gap, amp, dev);
    }

    // Az idő számít, nem a darab: így a félmozdulatok nem duplázzák meg a számot.
    function rate(n, gap, amp, dev) {
        if (n < 3) { return; }
        var uneven = dev / (n - 1);
        var score = (n - 1) * gap * Math.sqrt(amp) / (1.0 + 3.0 * uneven);
        if (score > _bestScore) { _bestScore = score; count = n; }
    }
}
