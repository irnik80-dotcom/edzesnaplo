import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

class MainDelegate extends WatchUi.BehaviorDelegate {
    var _view;
    var _w;
    var _sync;

    function initialize(view, workout, sync) {
        BehaviorDelegate.initialize();
        _view = view;
        _w = workout;
        _sync = sync;
    }

    function onTap(evt) {
        var c = evt.getCoordinates();
        var h = _view.hit(c[0], c[1]);
        if (h == null) { return false; }
        run(h[4], h[5]);
        return true;
    }

    // A felső gomb mindig a képernyő zöld gombja
    function onKey(evt) {
        if (evt.getKey() != WatchUi.KEY_ENTER) { return false; }
        var s = _w.state;
        if (s == ST_HOME) { run(_w.suggested() < 0 ? :refresh : :begin, null); }
        else if (s == ST_READY) { run(:start, null); }
        else if (s == ST_COUNT) { run(:end, null); }
        else if (s == ST_CONFIRM) { run(:confirm, null); }
        else if (s == ST_REST) { run(:skip, null); }
        else if (s == ST_ALLDONE) { run(:finish, null); }
        else if (s == ST_SAVED) { run(:home, null); }
        return true;
    }

    function onBack() {
        var s = _w.state;
        if (s == ST_PAIR || s == ST_HOME) { return false; }     // kilépés
        if (s == ST_SAVED) { run(:home, null); }
        else if (s == ST_COUNT) { _w.endSet(); }     // véletlen húzásnál se vesszen el a sorozat
        else { openMenu(); }
        WatchUi.requestUpdate();
        return true;
    }

    function onNextPage() {
        if (_w.state != ST_READY && _w.state != ST_REST) { return false; }
        openList();
        return true;
    }

    function run(action, value) {
        if (action == :digit) { digit(value); }
        else if (action == :refresh) { _sync.refresh(); }
        else if (action == :begin) { _w.begin(_w.suggested()); }
        else if (action == :days) { openDays(); }
        else if (action == :status) { openStatus(); }
        else if (action == :list) { openList(); }
        else if (action == :weight) { _w.changeWeight(value); }
        else if (action == :pass) { openSkip(); }
        else if (action == :start) { _w.startSet(); }
        else if (action == :end) { _w.endSet(); }
        else if (action == :reps) { _w.changeReps(value); }
        else if (action == :confirm) { _w.confirmSet(); }
        else if (action == :more) { _w.addRest(); }
        else if (action == :skip) { _w.state = ST_READY; }
        else if (action == :finish) { finish(); }
        else if (action == :home) { _w.state = ST_HOME; _sync.refresh(); }
        WatchUi.requestUpdate();
    }

    function finish() {
        var item = _w.finish();
        if (item != null) { _sync.enqueue(item); }
    }

    function digit(d) {
        if (_sync.busy) { return; }
        var c = _view.code;
        if (d.equals("<")) {
            if (c.length() > 0) { _view.code = c.substring(0, c.length() - 1); }
            return;
        }
        if (c.length() >= 8) { return; }
        _view.code = c + d;
        if (_view.code.length() == 8) {
            _sync.pair(_view.code);
            _view.code = "";
        }
    }

    // ---- menük ----
    function openDays() {
        var menu = new WatchUi.Menu2({ :title => "Melyik nap?" });
        for (var i = 0; i < _w.days.size(); i++) {
            menu.addItem(new WatchUi.MenuItem(_w.days[i][1], _w.days[i][3].size().toString() + " gyakorlat", i, {}));
        }
        WatchUi.pushView(menu, new PickDelegate(self, :day), WatchUi.SLIDE_UP);
    }

    function openList() {
        var menu = new WatchUi.Menu2({ :title => "Gyakorlatok" });
        var list = _w.day[3];
        for (var i = 0; i < list.size(); i++) {
            var e = list[i];
            menu.addItem(new WatchUi.MenuItem(e.name,
                (e.finished() ? "kész  " : (e.skipped ? "kihagyva  " : "")) + e.done.toString() + "/" + e.sets.toString(), i, {}));
            if (e == _w.ex) { menu.setFocus(i); }
        }
        WatchUi.pushView(menu, new PickDelegate(self, :exercise), WatchUi.SLIDE_UP);
    }

    // A kezdőképernyő tetejére koppintva: minden mai mérés
    function openStatus() {
        var menu = new WatchUi.Menu2({ :title => "Mai állapot" });
        row(menu, "Body Battery", _w.bodyBattery(), "");
        row(menu, "Stressz", _w.stress(), "");
        row(menu, "Regenerálódás", _w.recoveryHours(), " óra");
        var hr = _w.restingHr();
        var usual = _w.usualRestingHr();
        var note = hr != null && usual != null && hr >= usual + 5 ? " bpm, magas" : " bpm";
        row(menu, "Nyugalmi pulzus", hr, note);
        row(menu, "Véroxigén", _w.oxygen(), " %");
        row(menu, "Légzés", _w.respiration(), " /perc");
        WatchUi.pushView(menu, new PickDelegate(self, :info), WatchUi.SLIDE_UP);
    }

    function row(menu, label, value, unit) {
        menu.addItem(new WatchUi.MenuItem(label, value == null ? "nincs adat" : value.toString() + unit, label, {}));
    }

    // "Ma nem" gomb: mi legyen a gyakorlattal
    function openSkip() {
        var menu = new WatchUi.Menu2({ :title => "Ma nem?" });
        menu.addItem(new WatchUi.MenuItem("Kihagyom", "ma kimarad", :pass, {}));
        menu.addItem(new WatchUi.MenuItem("Később", "a sor végére", :later, {}));
        if (_w.ex.alts.size() > 0) {
            menu.addItem(new WatchUi.MenuItem("Csere", "másik gyakorlat", :swap, {}));
        }
        WatchUi.pushView(menu, new PickDelegate(self, :skipmenu), WatchUi.SLIDE_UP);
    }

    function openSwaps() {
        var menu = new WatchUi.Menu2({ :title => "Csere" });
        for (var i = 0; i < _w.ex.alts.size(); i++) {
            menu.addItem(new WatchUi.MenuItem(_w.ex.alts[i][2], null, i, {}));
        }
        WatchUi.pushView(menu, new PickDelegate(self, :alternative), WatchUi.SLIDE_UP);
    }

    function openMenu() {
        var menu = new WatchUi.Menu2({ :title => "Edzés" });
        menu.addItem(new WatchUi.MenuItem("Folytatás", null, :resume, {}));
        menu.addItem(new WatchUi.MenuItem("Gyakorlatok", null, :list, {}));
        if (_w.state == ST_CONFIRM) {
            menu.addItem(new WatchUi.MenuItem("Sorozat eldobása", null, :cancel, {}));
        }
        if (_w.setCount() > 0) {
            menu.addItem(new WatchUi.MenuItem("Utolsó sorozat törlése", null, :undo, {}));
            menu.addItem(new WatchUi.MenuItem("Befejezés", _w.setCount().toString() + " sorozat", :finish, {}));
        }
        menu.addItem(new WatchUi.MenuItem("Edzés elvetése", null, :discard, {}));
        WatchUi.pushView(menu, new PickDelegate(self, :menu), WatchUi.SLIDE_UP);
    }

    function picked(kind, id) {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (kind == :info) { return; }
        if (kind == :day) { _w.begin(id); }
        else if (kind == :exercise) { _w.pick(_w.day[3][id]); }
        else if (kind == :alternative) { _w.swap(id); }
        else if (kind == :skipmenu) {
            if (id == :pass) { _w.pass(); }
            else if (id == :later) { _w.later(); }
            else { openSwaps(); }
        }
        else if (id == :list) { openList(); }
        else if (id == :cancel) { _w.cancelSet(); }
        else if (id == :undo) { _w.undo(); }
        else if (id == :finish) { finish(); }
        else if (id == :discard) {
            WatchUi.pushView(new WatchUi.Confirmation("Elveted az edzést?"), new DiscardDelegate(_w), WatchUi.SLIDE_UP);
        }
        WatchUi.requestUpdate();
    }
}

class PickDelegate extends WatchUi.Menu2InputDelegate {
    var _owner;
    var _kind;

    function initialize(owner, kind) {
        Menu2InputDelegate.initialize();
        _owner = owner;
        _kind = kind;
    }

    function onSelect(item) {
        _owner.picked(_kind, item.getId());
    }
}

class DiscardDelegate extends WatchUi.ConfirmationDelegate {
    var _workout;

    function initialize(workout) {
        ConfirmationDelegate.initialize();
        _workout = workout;
    }

    function onResponse(response) {
        if (response == WatchUi.CONFIRM_YES) { _workout.discard(); }
        return true;
    }
}
