package fried;

// Starts a program that has no scenes: the main window as project.fried describes it, a layer on it, and the loop. It draws only when its screen may have changed. See docs/architecture/apps.md.
class App {
	// bottom makes the layer of the bottom screen of a console with two. Only when it is given is that screen opened, and its touch screen reports only to a window on it.
	public static function run(main:Void->Layer, ?bottom:Void->Layer):Void {
		Application.init();
		MainWindow.open();
		Time.setFixedRate(Project.physicsRate());
		Project.loadInputMaps();
		Application.redrawOnDemand = true;
		MainWindow.renderer.pushLayer(main());
		if (bottom != null) {
			var screen = MainWindow.bottomRenderer();
			if (screen != null) {
				screen.pushLayer(bottom());
			}
		}
		Application.run(function(delta) {});
		MainWindow.close();
		Application.shutdown();
	}
}
