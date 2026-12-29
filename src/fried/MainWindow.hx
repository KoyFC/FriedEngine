package fried;

import fried.graphics.Color;
import fried.graphics.Renderer;
import fried.io.Filesystem;

// The window and renderers a program opens the way project.fried describes them, which Bootstrap and App share.
class MainWindow {
	public static var window(default, null):Window;
	public static var renderer(default, null):Renderer;

	static var bottomWindow:Null<Window>;
	static var bottom:Null<Renderer>;

	// The size is the project's display unless both a width and a height are given. Closing the window quits.
	public static function open(width:Int = 0, height:Int = 0):Void {
		var isSized = width > 0 && height > 0;
		window = new Window(Project.windowTitle(), isSized ? width : Project.displayWidth(), isSized ? height : Project.displayHeight());
		var icon = Filesystem.resolveAsset("game", "icon.png");
		if (Filesystem.exists(icon)) {
			window.setIcon(icon);
		}
		window.onClose = Application.quit;
		renderer = createRenderer(window);
		if (!Project.vsync()) {
			Application.targetFps = Project.defaultTargetFramerate();
		}
	}

	// The renderer of the bottom screen of a console with two, made the first time something needs it, or null where the platform has one screen. The window is the screen, so its size is the screen's.
	public static function bottomRenderer():Null<Renderer> {
		if (bottom == null && Window.maxCount > 1) {
			bottomWindow = new Window(Project.windowTitle(), 320, 240);
			bottom = createRenderer(bottomWindow);
		}
		return bottom;
	}

	// Destroys every renderer, the program's own included, and then the windows opened here.
	public static function close():Void {
		Application.destroyRenderers();
		window.destroy();
		if (bottomWindow != null) {
			bottomWindow.destroy();
			bottomWindow = null;
			bottom = null;
		}
	}

	static function createRenderer(target:Window):Renderer {
		var created = Application.createRenderer(target, Project.vsync());
		created.drawColor = Color.rgb(24, 24, 32);
		return created;
	}
}
