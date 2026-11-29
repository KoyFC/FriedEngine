package components;

import fried.Log;
import fried.physics3d.Body3D;
import fried.physics3d.Physics3D;
import fried.scene.Component;
import fried.scene.Transform3D;

// Reports where the crate and the ball of the scene are each second, what they touch, and what a ray down from above finds, which reads the same on every physics backend.
@:serializable
class PhysicsDemo3D extends Component {
	public var crate:Body3D;
	public var ball:Body3D;

	var elapsed:Float = 0.0;
	var reported:Int = 0;

	public function new(crate:Body3D, ball:Body3D) {
		super();
		this.crate = crate;
		this.ball = ball;
	}

	override function update(delta:Float):Void {
		elapsed += delta;
		if (elapsed < reported + 1) {
			return;
		}
		reported++;
		var crateAt = crate.gameObject.getComponent(Transform3D);
		var ballAt = ball.gameObject.getComponent(Transform3D);
		var hit = Physics3D.raycast(gameObject.scene, 0, 10, 6, 0, -1, 0, 100);
		Log.info('t=$reported crate y=${round(crateAt.worldY)} rotY=${Std.int(crateAt.rotationY)} touching=${crate.contacts.length} ball y=${round(ballAt.worldY)} touching=${ball.contacts.length} ray=${hit == null ? "none" : Std.string(round(hit.y))}');
	}

	static function round(value:Float):Float {
		return Math.round(value * 100) / 100;
	}
}
