package fried.physics3d;

import fried.physics2d.BodyType;
import fried.scene.Component;
import fried.scene.Transform3D;

// Moves its object under the 3D physics world of its scene. Its Collider3D is on the same object, or on its first child. A Static body does not move, a Kinematic one moves by its velocity and is stopped by the solids it meets, and a Dynamic one is pulled by gravity as well. A body whose collider is a trigger is never stopped. Velocity and gravity are world amounts, whatever turns or scales the parents.
//
// `contacts` holds what touches the body. The kinematic backend does not turn bodies and only reports the contacts of the last step; a rigid body backend (jolt) also turns them, bounces them and slides them with friction.
@:serializable
@:allow(fried.physics3d)
class Body3D extends Component {
	public var bodyType:BodyType;

	// Meters a second.
	public var velocityX:Float;
	public var velocityY:Float;
	public var velocityZ:Float;

	// How much of the project's gravity pulls on a dynamic body.
	public var gravityScale:Float;

	// What only a rigid body world uses: degrees a second about each axis, whether the body turns, and whether it is checked against what it could pass through at speed.
	public var angularVelocityX:Float;
	public var angularVelocityY:Float;
	public var angularVelocityZ:Float;
	public var fixedRotation:Bool;
	public var bullet:Bool;

	@:noSerialize public var contacts(default, null):Array<Collider3D>;
	@:noSerialize public var isBlockedX(default, null):Bool;
	@:noSerialize public var isBlockedY(default, null):Bool;
	@:noSerialize public var isBlockedZ(default, null):Bool;

	var target:Transform3D;
	var collider:Collider3D;
	var world:PhysicsBackend3D;

	// Where a rigid body world keeps the body: its handle, and the world position and rotation the object was last read back at.
	var handle:Int = -1;
	var lastX:Float;
	var lastY:Float;
	var lastZ:Float;
	var lastRotationX:Float;
	var lastRotationY:Float;
	var lastRotationZ:Float;
	var wasOn:Bool;

	// For the kinematic world, under a parent that is turned or scaled: a position written to the object comes back rounded, so the body moves this one in the world and only writes it out. `seen` is what the object read back: any other value means it has been moved since.
	var isHeld:Bool = false;
	var heldX:Float;
	var heldY:Float;
	var heldZ:Float;
	var seenX:Float;
	var seenY:Float;
	var seenZ:Float;

	public function new(velocityX:Float = 0.0, velocityY:Float = 0.0, velocityZ:Float = 0.0) {
		super();
		this.velocityX = velocityX;
		this.velocityY = velocityY;
		this.velocityZ = velocityZ;
		bodyType = BodyType.Kinematic;
		gravityScale = 1.0;
		angularVelocityX = 0.0;
		angularVelocityY = 0.0;
		angularVelocityZ = 0.0;
		fixedRotation = false;
		bullet = false;
		contacts = [];
		isBlockedX = false;
		isBlockedY = false;
		isBlockedZ = false;
	}

	override function start():Void {
		target = gameObject.getComponentInParent(Transform3D);
		if (target == null) {
			throw 'A Body3D needs a Transform3D to move, on its object or above it, and ${gameObject.name} has none.';
		}
		collider = target.gameObject.getComponent(Collider3D);
		if (collider == null) {
			for (index in 0...target.childCount) {
				collider = target.getChild(index).gameObject.getComponent(Collider3D);
				if (collider != null) {
					break;
				}
			}
		}
		if (collider == null) {
			throw 'A Body3D needs a Collider3D on its object or its first child, and ${gameObject.name} has none.';
		}
		world = Physics3DBackend.of(gameObject.scene);
		world.addBody(this);
	}

	// Adds to the velocity, as the body weighs one: the push of a force over one step, or an impulse at once.
	public function applyForce(x:Float, y:Float, z:Float):Void {
		velocityX += x / Project.physicsRate();
		velocityY += y / Project.physicsRate();
		velocityZ += z / Project.physicsRate();
	}

	public function applyImpulse(x:Float, y:Float, z:Float):Void {
		velocityX += x;
		velocityY += y;
		velocityZ += z;
	}

	override function onDestroy():Void {
		if (world != null) {
			world.removeBody(this);
		}
	}
}
