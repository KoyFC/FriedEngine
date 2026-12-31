package components;

import fried.Log;
import fried.navigation3d.NavigationAgent3D;
import fried.physics3d.Body3D;
import fried.scene.Component;

// Sends the walker of the scene from one point to the next, up the ramp and back. It stays where it is on the platforms without navigation3d, which have no agent.
@:serializable
class NavigationDemo extends Component {
	static final ROUTE:Array<Array<Float>> = [[-5.0, 0.0, 10.0], [4.0, 1.2, 11.5], [-5.0, 0.0, 2.0], [5.0, 0.0, 2.0]];

	public var walker:Body3D;

	var next:Int = 0;

	public function new(walker:Body3D) {
		super();
		this.walker = walker;
	}

	override function update(delta:Float):Void {
		var agent = walker.gameObject.getComponent(NavigationAgent3D);
		if (agent == null || agent.hasPath) {
			return;
		}
		var point = ROUTE[next];
		agent.setDestination(point[0], point[1], point[2]);
		if (agent.hasPath) {
			Log.info('Walking to ${point.join(" ")}');
			next = (next + 1) % ROUTE.length;
		}
	}
}
