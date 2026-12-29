import fried.Application;
import fried.Project;
import fried.Window;
import fried.graphics.Color;

// A program with no scenes: a window, a renderer and a layer of its own.
class Main {
	static function main():Void {
		Application.init();
		var window = new Window(Project.windowTitle(), Project.displayWidth(), Project.displayHeight());
		window.onClose = Application.quit;
		var renderer = Application.createRenderer(window, Project.vsync());
		renderer.drawColor = Color.rgb(24, 24, 32);
		renderer.pushLayer(new Home());
		Application.redrawOnDemand = true;

		// The touch screen of a console with two screens only reports to a window on it.
		var bottomWindow:Null<Window> = null;
		if (Window.maxCount > 1) {
			bottomWindow = new Window(Project.windowTitle(), 320, 240);
			Application.createRenderer(bottomWindow, Project.vsync()).drawColor = renderer.drawColor;
		}

		Application.run(function(delta) {});

		Application.destroyRenderers();
		window.destroy();
		if (bottomWindow != null) {
			bottomWindow.destroy();
		}
		Application.shutdown();
	}
}
