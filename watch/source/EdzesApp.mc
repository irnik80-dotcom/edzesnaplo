import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class EdzesApp extends Application.AppBase {
    var workout;
    var sync;

    function initialize() {
        AppBase.initialize();
        workout = new Workout();
        sync = new Sync(workout);
    }

    function onStop(state) {
        workout.shutdown();
    }

    function getInitialView() {
        var view = new MainView(workout, sync);
        return [view, new MainDelegate(view, workout, sync)];
    }
}
