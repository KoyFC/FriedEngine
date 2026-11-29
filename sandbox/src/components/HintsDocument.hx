package components;

import fried.Bootstrap;
import fried.ui.UIDocument;

// The controls panel of ui/hints.html, which shows how many times the sandbox has started.
@:ui("ui/hints.html")
@:serializable
class HintsDocument extends UIDocument {
	var runs:Int = 0;

	override function start():Void {
		super.start();
		runs = SandboxShell.of().runCount;
		SmallScreens.mark(root, Bootstrap.renderer);
	}
}
