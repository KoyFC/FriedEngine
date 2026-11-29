package components;

import fried.scene.Component;
import fried.scene.Label;

// The sandbox's interface, a scene of its own that the world scene instances: the controls panel, a document, and the icons down the right edge. Its object has the Canvas that draws it.
@:serializable
class SandboxInterface extends Component {
	override function start():Void {
		gameObject.getById("region-label", Label).font = SandboxShell.of().font;
	}
}
