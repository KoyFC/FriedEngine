package fried.physics2d;

import fried.scene.Component;
import fried.scene.Transform2D;

// Moves its object by its velocity in every fixed step, and stops it against the solid colliders of the scene, one axis at a time so a run into a wall still slides along it. Its Collider2D is on the same object, or on its first child. Velocity and gravity are world amounts, whatever turns or scales the parents.
//
// A body whose Collider2D is a trigger is never stopped: it moves freely and `contacts` holds everything its collider overlaps that its mask names, solid or not. Any other body is stopped by the solid colliders of the layers its mask names, and `contacts` holds those that stopped it and then the triggers it overlaps. An object that moved earlier in the same step is an obstacle for those after it, in tree order.
@:serializable
@:allow(fried.scene)
@:allow(fried.physics2d)
class Body2D extends Component {
	public var bodyType:BodyType;

	// Pixels a second.
	public var velocityX:Single;
	public var velocityY:Single;

	// How much of the project's gravity pulls on a dynamic body.
	public var gravityScale:Single;

	// What only a rigid body world uses: degrees a second, whether the body turns, and whether it is checked against what it could pass through at speed.
	public var angularVelocity:Single;
	public var fixedRotation:Bool;
	public var bullet:Bool;

	@:noSerialize public var contacts(default, null):Array<Collider2D>;
	@:noSerialize public var isBlockedX(default, null):Bool;
	@:noSerialize public var isBlockedY(default, null):Bool;

	// A pixel is 4096 units of a collider's box (see FixedPoint).
	static inline var UNIT:Float = 1.0 / 4096.0;
	static inline var ZERO:Single = 0.0;
	static inline var GRAVITY_X:Single = Project.physics2dGravityX();
	static inline var GRAVITY_Y:Single = Project.physics2dGravityY();

	var target:Transform2D;
	var collider:Collider2D;

	// Where a physics world keeps the body, when the project's backend for the platform is one: its handle, the colliders waiting for it to exist, and what the object was last given or read back.
	var world:PhysicsBackend2D;
	var handle:Int = -1;
	var pending:Array<Collider2D> = [];
	var lastX:Float;
	var lastY:Float;
	var lastRotation:Float;
	var wasOn:Bool;

	var sceneBodies:Null<SceneBodies2D>;

	// Under a parent that is turned or scaled, a position written to the object comes back rounded, so the body moves this one in the world and only writes it out. `seen` is what the object read back: any other value means it has been moved since.
	var isHeld:Bool = false;
	var heldX:Single;
	var heldY:Single;
	var seenX:Single;
	var seenY:Single;

	public function new(velocityX:Single = 0.0, velocityY:Single = 0.0) {
		super();
		this.velocityX = velocityX;
		this.velocityY = velocityY;
		bodyType = BodyType.Kinematic;
		gravityScale = 1.0;
		angularVelocity = 0.0;
		fixedRotation = false;
		bullet = false;
		contacts = [];
		isBlockedX = false;
		isBlockedY = false;
	}

	// SceneBodies2D keeps a list of the bodies for the fixed step, which a flag in the same word asks for.
	override function hookFlags():Int {
		return super.hookFlags() | 32;
	}

	override function sceneEntered():Void {
		sceneBodies = SceneBodies2D.of(gameObject.scene);
	}

	override function sceneLeft():Void {
		sceneBodies = null;
	}

	override function start():Void {
		target = gameObject.getComponentInParent(Transform2D);
		if (target == null) {
			throw 'A Body2D needs a Transform2D to move, on its object or above it, and ${gameObject.name} has none.';
		}
		world = Physics2DBackend.of(gameObject.scene);
		if (world != null) {
			world.addBody(this);
			return;
		}
		collider = target.gameObject.getComponent(Collider2D);
		if (collider == null) {
			for (index in 0...target.childCount) {
				collider = target.getChild(index).gameObject.getComponent(Collider2D);
				if (collider != null) {
					break;
				}
			}
		}
		if (collider == null) {
			throw 'A Body2D needs a Collider2D on its object or its first child, and ${gameObject.name} has none.';
		}
	}

	// Adds to the velocity, as the body weighs one: the push of a force over one step, or an impulse at once.
	public function applyForce(x:Single, y:Single):Void {
		velocityX += x / Project.physicsRate();
		velocityY += y / Project.physicsRate();
	}

	public function applyImpulse(x:Single, y:Single):Void {
		velocityX += x;
		velocityY += y;
	}

	override function onDestroy():Void {
		if (world != null) {
			world.removeBody(this);
		}
	}

	function step(delta:Single):Void {
		if (world != null) {
			return;
		}
		contacts.resize(0);
		isBlockedX = false;
		isBlockedY = false;
		if (bodyType == BodyType.Static) {
			return;
		}
		if (bodyType == BodyType.Dynamic) {
			velocityX += GRAVITY_X * gravityScale * delta;
			velocityY += GRAVITY_Y * gravityScale * delta;
		}
		var isPlain = target.isParentPlain();
		if (isPlain) {
			isHeld = false;
		} else {
			hold();
		}
		if (collider.boundsDirty) {
			collider.refreshBounds();
		}
		var dx:Single = velocityX * delta;
		var dy:Single = velocityY * delta;

		// Everything the box can reach in this step, a unit wider each way for the rounding of the move, asked for once: nothing else moves until the step is over.
		var moveX = FixedPoint.point(dx);
		var moveY = FixedPoint.point(dy);
		var nearby = sceneBodies.colliderCandidates((moveX < 0 ? collider.boundsLeft + moveX : collider.boundsLeft) - 1,
			(moveY < 0 ? collider.boundsTop + moveY : collider.boundsTop) - 1, (moveX > 0 ? collider.boundsRight + moveX : collider.boundsRight) + 1,
			(moveY > 0 ? collider.boundsBottom + moveY : collider.boundsBottom) + 1);

		if (collider.isTrigger) {
			if (isPlain) {
				target.translate(dx, dy);
			} else {
				moveHeld(dx, dy);
			}
			collectOverlaps(nearby, false);
		} else {
			var touch = isPlain ? 0 : rounding();
			if (dx != ZERO) {
				var isPositive = dx > ZERO;
				if (isPlain) {
					target.x += dx;
				} else {
					moveHeld(dx, ZERO);
				}
				var depth = depthInto(nearby, true, isPositive, touch);
				isBlockedX = depth > 0;
				if (isBlockedX) {
					var back = (isPositive ? -depth : depth) * UNIT;
					if (isPlain) {
						target.x += back;
					} else {
						heldX += back;
						collider.moved();
					}
				}
			}
			if (dy != ZERO) {
				var isPositive = dy > ZERO;
				if (isPlain) {
					target.y += dy;
				} else {
					moveHeld(ZERO, dy);
				}
				var depth = depthInto(nearby, false, isPositive, touch);
				isBlockedY = depth > 0;
				if (isBlockedY) {
					var back = (isPositive ? -depth : depth) * UNIT;
					if (isPlain) {
						target.y += back;
					} else {
						heldY += back;
						collider.moved();
					}
				}
			}
			collectOverlaps(nearby, true);
		}
		if (!isPlain && (dx != ZERO || dy != ZERO)) {
			release();
		}
		if (bodyType == BodyType.Dynamic) {
			if (isBlockedX) {
				velocityX = ZERO;
			}
			if (isBlockedY) {
				velocityY = ZERO;
			}
		}
		ColliderGrid.sortByOrder(contacts);
	}

	function hold():Void {
		var atX = target.worldX;
		var atY = target.worldY;
		if (!isHeld || atX != seenX || atY != seenY) {
			isHeld = true;
			heldX = seenX = atX;
			heldY = seenY = atY;
		}
		collider.holder = this;
		collider.moved();
	}

	function moveHeld(dx:Single, dy:Single):Void {
		heldX += dx;
		heldY += dy;
		collider.moved();
	}

	// Writes the held position to the object. An axis a parent has scaled to nothing takes no position, so there the body stays where the object is.
	function release():Void {
		target.moveInWorld(heldX, heldY);
		seenX = target.worldX;
		seenY = target.worldY;
		isHeld = !target.hasParentScaledAway();
		collider.moved();
	}

	// How far two boxes may be into each other and only be touching, in units of a box, where positions have been through a turned or scaled parent: a few units in the last place of the body's farthest edge.
	function rounding():Int {
		var farthest = collider.boundsRight > -collider.boundsLeft ? collider.boundsRight : -collider.boundsLeft;
		var down = collider.boundsBottom > -collider.boundsTop ? collider.boundsBottom : -collider.boundsTop;
		return 4 + ((down > farthest ? down : farthest) >> 20);
	}

	// How deep the body is in the deepest solid it ran into along an axis. Backing out by that leaves it touching and not short of it. A solid it is no more than `touch` into across the axis is one it slides along.
	function depthInto(list:Array<Collider2D>, isAxisX:Bool, isPositive:Bool, touch:Int):Int {
		if (collider.boundsDirty) {
			collider.refreshBounds();
		}
		var count = list.length;
		var index = 0;
		var depth = 0;
		while (index < count) {
			var other = list[index];
			index++;
			if (!isCandidate(other) || other.isTrigger) {
				continue;
			}
			if (other.boundsDirty) {
				other.refreshBounds();
			}
			if (!(collider.boundsLeft < other.boundsRight && collider.boundsRight > other.boundsLeft && collider.boundsTop < other.boundsBottom
				&& collider.boundsBottom > other.boundsTop)) {
				continue;
			}
			if (touch > 0 && (isAxisX ? collider.boundsBottom - other.boundsTop <= touch || other.boundsBottom - collider.boundsTop <= touch
				: collider.boundsRight - other.boundsLeft <= touch || other.boundsRight - collider.boundsLeft <= touch)) {
				continue;
			}
			var penetration:Int;
			if (isAxisX) {
				penetration = isPositive ? collider.boundsRight - other.boundsLeft : other.boundsRight - collider.boundsLeft;
			} else {
				penetration = isPositive ? collider.boundsBottom - other.boundsTop : other.boundsBottom - collider.boundsTop;
			}
			if (penetration > depth) {
				depth = penetration;
			}
			if (contacts.indexOf(other) < 0) {
				contacts.push(other);
			}
		}
		return depth;
	}

	// What the body overlaps once it has moved: the triggers for a solid body, and everything for a trigger one.
	function collectOverlaps(list:Array<Collider2D>, onlyTriggers:Bool):Void {
		if (collider.boundsDirty) {
			collider.refreshBounds();
		}
		var count = list.length;
		var index = 0;
		while (index < count) {
			var other = list[index];
			index++;
			if (!isCandidate(other) || (onlyTriggers && !other.isTrigger)) {
				continue;
			}
			if (other.boundsDirty) {
				other.refreshBounds();
			}
			if (collider.boundsLeft < other.boundsRight && collider.boundsRight > other.boundsLeft && collider.boundsTop < other.boundsBottom
				&& collider.boundsBottom > other.boundsTop) {
				contacts.push(other);
			}
		}
	}

	// A collider this body's mask names, other than the ones on the node it moves.
	inline function isCandidate(other:Collider2D):Bool {
		return other.isOn && other.transform != target && other.transform.parent != target && (other.collisionLayer & collider.collisionMask) != 0;
	}
}
