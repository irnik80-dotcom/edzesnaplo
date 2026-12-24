import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.PersistedContent;
import Toybox.WatchUi;

// Kapcsolat az edzésnaplóval a telefonon keresztül (Firestore REST).
// Fiók és jelszó nincs az órán, csak a párosításkor kapott kulcs.
class Sync {
    const BASE = "https://firestore.googleapis.com/v1/projects/coniuga80/databases/(default)/documents/";

    var message = "";
    var busy = false;
    var _workout;
    var _sending = null;

    function initialize(workout) {
        _workout = workout;
    }

    function key() { return Application.Storage.getValue("key"); }

    function get(path, callback) {
        busy = true;
        Communications.makeWebRequest(BASE + path, null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, callback);
    }

    function field(data, name) {
        if (!(data instanceof Dictionary) || data["fields"] == null) { return null; }
        var f = data["fields"][name];
        return f == null ? null : f["stringValue"];
    }

    // ---- párosítás ----
    function pair(code) {
        message = "Kapcsolódás...";
        get("gymPair/" + code, method(:onPair));
    }

    function onPair(code, data) {
        busy = false;
        var k = code == 200 ? field(data, "key") : null;
        if (k != null) {
            Application.Storage.setValue("key", k);
            refresh();
        } else {
            message = code == 404 || code == 403 ? "Hibás vagy lejárt kód" : offline(code);
        }
        WatchUi.requestUpdate();
    }

    // ---- terv letöltése ----
    function refresh() {
        if (key() == null || busy) { return; }
        message = "Terv frissítése...";
        get("gymWatch/" + key(), method(:onPlan));
    }

    function onPlan(code, data) {
        busy = false;
        var text = code == 200 ? field(data, "days") : null;
        if (text != null) {
            _workout.setPlan(text);
            message = "";
            if (_workout.state == ST_PAIR) { _workout.state = ST_HOME; }
            flush();
        } else if (code == 404) {
            // a naplóban leválasztották az órát
            message = "Az óra le van választva";
            if (_workout.day == null) {
                Application.Storage.deleteValue("key");
                _workout.state = ST_PAIR;
            }
        } else {
            message = offline(code);
        }
        WatchUi.requestUpdate();
    }

    function offline(code) {
        if (code == -104 || code == -2 || code == -300) { return "Nincs telefonkapcsolat"; }
        return "Hiba: " + code;
    }

    // ---- kész edzések feltöltése ----
    function enqueue(item) {
        Application.Storage.setValue("s" + item[0], item[1]);
        var ids = pending();
        ids.add(item[0]);
        Application.Storage.setValue("queue", ids);
        flush();
    }

    function pending() {
        var ids = Application.Storage.getValue("queue");
        return ids == null ? [] : ids;
    }

    function flush() {
        var ids = pending();
        if (ids.size() == 0 || busy || key() == null) { return; }
        _sending = ids[0];
        var text = Application.Storage.getValue("s" + _sending);
        if (text == null) { drop(); return; }
        busy = true;
        message = "Feltöltés...";
        Communications.makeWebRequest(BASE + "gymWatch/" + key() + "/in?documentId=" + _sending,
            { "fields" => { "s" => { "stringValue" => text } } }, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onSent));
    }

    function onSent(code as Number, data as Dictionary or String or ByteArray or PersistedContent.Iterator or Null) as Void {
        busy = false;
        // 409: egy korábbi próbálkozás már célba ért
        if (code == 200 || code == 409) {
            message = "Feltöltve a naplóba";
            drop();
        } else {
            message = "Feltöltésre vár (" + code + ")";
        }
        WatchUi.requestUpdate();
    }

    function drop() {
        var ids = pending();
        Application.Storage.deleteValue("s" + ids[0]);
        Application.Storage.setValue("queue", ids.slice(1, ids.size()));
        flush();
    }
}
