package fried.physics3d;

import fried.physics2d.BodyType;

// The default backend of physics3d, which runs on every platform: axis aligned boxes, moved by their velocity and stopped one axis at a time, so a run into a wall still slides along it. It does not turn bodies, bounce them or give them friction, and every shape is its box.
class Kinematic3DWorld implements PhysicsBackend3D {
	static inline var GRAVITY_X:Float = Project.physics3dGravityX();
	static inline var GRAVITY_Y:Float = Project.physics3dGravityY();
	static inline var GRAVITY_Z:Float = Project.physics3dGravityZ();
	static inline var PARALLEL_EPSILON:Float = 0.000001;

	var bodies:Array<Body3D> = [];
	var colliders:Array<Collider3D> = [];

	public function new() {}

	public function addBody(body:Body3D):Void {
		bodies.push(body);
	}

	public function removeBody(body:Body3D):Void {
		bodies.remove(body);
		body.isHeld = false;
	}

	public function addCollider(collider:Collider3D):Void {
		colliders.push(collider);
	}

	public function removeCollider(collider:Collider3D):Void {
		colliders.remove(collider);
	}

	public function rebuildCollider(collider:Collider3D):Void {}

	public function step(delta:Float):Void {
		for (body in bodies) {
			if (body.isOn) {
				move(body, delta);
			}
		}
	}

	function move(body:Body3D, delta:Float):Void {
		var contacts = body.contacts;
		contacts.resize(0);
		body.isBlockedX = false;
		body.isBlockedY = false;
		body.isBlockedZ = false;
		if (body.bodyType == BodyType.Static) {
			return;
		}
		var isDynamic = body.bodyType == BodyType.Dynamic;
		if (isDynamic) {
			body.velocityX += GRAVITY_X * body.gravityScale * delta;
			body.velocityY += GRAVITY_Y * body.gravityScale * delta;
			body.velocityZ += GRAVITY_Z * body.gravityScale * delta;
		}
		var target = body.target;
		var isPlain = target.isParentPlain();
		if (isPlain) {
			body.isHeld = false;
		} else {
			hold(body);
		}
		var dx = body.velocityX * delta;
		var dy = body.velocityY * delta;
		var dz = body.velocityZ * delta;
		if (body.collider.isTrigger) {
			if (isPlain) {
				target.translate(dx, dy, dz);
			} else {
				body.heldX += dx;
				body.heldY += dy;
				body.heldZ += dz;
				release(body);
			}
			collectOverlaps(body, false);
			return;
		}
		if (dx != 0.0) {
			var isPositive = dx > 0.0;
			if (isPlain) {
				target.x += dx;
			} else {
				body.heldX += dx;
			}
			var depth = depthInto(body, 0, isPositive, isPlain);
			body.isBlockedX = depth > 0.0;
			if (body.isBlockedX) {
				var back = isPositive ? -depth : depth;
				if (isPlain) {
					target.x += back;
				} else {
					body.heldX += back;
				}
			}
		}
		if (dy != 0.0) {
			var isPositive = dy > 0.0;
			if (isPlain) {
				target.y += dy;
			} else {
				body.heldY += dy;
			}
			var depth = depthInto(body, 1, isPositive, isPlain);
			body.isBlockedY = depth > 0.0;
			if (body.isBlockedY) {
				var back = isPositive ? -depth : depth;
				if (isPlain) {
					target.y += back;
				} else {
					body.heldY += back;
				}
			}
		}
		if (dz != 0.0) {
			var isPositive = dz > 0.0;
			if (isPlain) {
				target.z += dz;
			} else {
				body.heldZ += dz;
			}
			var depth = depthInto(body, 2, isPositive, isPlain);
			body.isBlockedZ = depth > 0.0;
			if (body.isBlockedZ) {
				var back = isPositive ? -depth : depth;
				if (isPlain) {
					target.z += back;
				} else {
					body.heldZ += back;
				}
			}
		}
		collectOverlaps(body, true);
		if (!isPlain && (dx != 0.0 || dy != 0.0 || dz != 0.0)) {
			release(body);
		}
		if (isDynamic) {
			if (body.isBlockedX) {
				body.velocityX = 0.0;
			}
			if (body.isBlockedY) {
				body.velocityY = 0.0;
			}
			if (body.isBlockedZ) {
				body.velocityZ = 0.0;
			}
		}
	}

	function hold(body:Body3D):Void {
		var target = body.target;
		var atX = target.worldX;
		var atY = target.worldY;
		var atZ = target.worldZ;
		if (!body.isHeld || atX != body.seenX || atY != body.seenY || atZ != body.seenZ) {
			body.isHeld = true;
			body.heldX = body.seenX = atX;
			body.heldY = body.seenY = atY;
			body.heldZ = body.seenZ = atZ;
		}
		body.collider.holder = body;
	}

	// Writes the held position to the object. An axis a parent has scaled to nothing takes no position, so there the body stays where the object is.
	function release(body:Body3D):Void {
		var target = body.target;
		target.placeInWorld(body.heldX, body.heldY, body.heldZ);
		body.seenX = target.worldX;
		body.seenY = target.worldY;
		body.seenZ = target.worldZ;
		body.isHeld = !target.hasParentScaledAway();
	}

	// How deep the body is in the deepest solid it ran into along an axis. Backing out by that leaves it touching and not short of it. Under a turned or scaled parent, a solid it is only into across the axis by rounding is one it slides along.
	function depthInto(body:Body3D, axis:Int, isPositive:Bool, isPlain:Bool):Float {
		var collider = body.collider;
		collider.refreshBounds();
		var touch = isPlain ? 0.0 : rounding(collider);
		var depth = 0.0;
		for (other in colliders) {
			if (!isCandidate(body, other) || other.isTrigger) {
				continue;
			}
			other.refreshBounds();
			if (!collider.overlapsBounds(other) || (!isPlain && onlyTouches(collider, other, axis, touch))) {
				continue;
			}
			var penetration = switch (axis) {
				case 0: isPositive ? collider.maxX - other.minX : other.maxX - collider.minX;
				case 1: isPositive ? collider.maxY - other.minY : other.maxY - collider.minY;
				case _: isPositive ? collider.maxZ - other.minZ : other.maxZ - collider.minZ;
			}
			if (penetration > depth) {
				depth = penetration;
			}
			if (body.contacts.indexOf(other) < 0) {
				body.contacts.push(other);
			}
		}
		return depth;
	}

	// How far into each other two boxes may be and only be touching, where positions have been through a turned or scaled parent: a few units in the last place of a Single, which the world's x and y are, at the body's farthest edge.
	function rounding(collider:Collider3D):Float {
		var farthest = Math.max(Math.abs(collider.minX), Math.abs(collider.maxX));
		farthest = Math.max(farthest, Math.max(Math.abs(collider.minY), Math.abs(collider.maxY)));
		farthest = Math.max(farthest, Math.max(Math.abs(collider.minZ), Math.abs(collider.maxZ)));
		return 0.00001 + farthest / 1048576.0;
	}

	function onlyTouches(one:Collider3D, other:Collider3D, axis:Int, touch:Float):Bool {
		return (axis != 0 && (one.maxX - other.minX <= touch || other.maxX - one.minX <= touch))
			|| (axis != 1 && (one.maxY - other.minY <= touch || other.maxY - one.minY <= touch))
			|| (axis != 2 && (one.maxZ - other.minZ <= touch || other.maxZ - one.minZ <= touch));
	}

	// What the body overlaps once it has moved: the triggers for a solid body, and everything for a trigger one.
	function collectOverlaps(body:Body3D, onlyTriggers:Bool):Void {
		var collider = body.collider;
		collider.refreshBounds();
		for (other in colliders) {
			if (!isCandidate(body, other) || (onlyTriggers && !other.isTrigger)) {
				continue;
			}
			other.refreshBounds();
			if (collider.overlapsBounds(other) && body.contacts.indexOf(other) < 0) {
				body.contacts.push(other);
			}
		}
	}

	// A collider this body's mask names, other than the ones on the object it moves.
	inline function isCandidate(body:Body3D, other:Collider3D):Bool {
		return other.isOn && other.transform != body.target && other.transform.parent != body.target && (other.collisionLayer & body.collider.collisionMask) != 0;
	}

	public function raycast(originX:Float, originY:Float, originZ:Float, directionX:Float, directionY:Float, directionZ:Float, maxDistance:Float):Null<RaycastHit3D> {
		var length = Math.sqrt(directionX * directionX + directionY * directionY + directionZ * directionZ);
		if (length == 0.0) {
			return null;
		}
		var origin = [originX, originY, originZ];
		var unit = [directionX / length, directionY / length, directionZ / length];
		var nearest:Collider3D = null;
		var nearestDistance = maxDistance;
		var nearestAxis = 0;
		var nearestSign = 0.0;
		for (collider in colliders) {
			if (!collider.isOn) {
				continue;
			}
			collider.refreshBounds();
			var low = [collider.minX, collider.minY, collider.minZ];
			var high = [collider.maxX, collider.maxY, collider.maxZ];
			var entry = 0.0;
			var exit = maxDistance;
			var entryAxis = -1;
			var entrySign = 0.0;
			var isMissed = false;
			for (axis in 0...3) {
				if (Math.abs(unit[axis]) < PARALLEL_EPSILON) {
					if (origin[axis] < low[axis] || origin[axis] >= high[axis]) {
						isMissed = true;
						break;
					}
					continue;
				}
				var inverse = 1.0 / unit[axis];
				var toLow = (low[axis] - origin[axis]) * inverse;
				var toHigh = (high[axis] - origin[axis]) * inverse;
				var axisEntry = toLow < toHigh ? toLow : toHigh;
				var axisExit = toLow < toHigh ? toHigh : toLow;
				if (axisEntry > entry) {
					entry = axisEntry;
					entryAxis = axis;
					entrySign = unit[axis] > 0.0 ? -1.0 : 1.0;
				}
				if (axisExit < exit) {
					exit = axisExit;
				}
				if (entry > exit) {
					isMissed = true;
					break;
				}
			}
			if (isMissed) {
				continue;
			}
			if (entry < nearestDistance || (entry == nearestDistance && nearest != null)) {
				nearest = collider;
				nearestDistance = entry;
				nearestAxis = entryAxis;
				nearestSign = entrySign;
			}
		}
		if (nearest == null) {
			return null;
		}
		return new RaycastHit3D(nearest, nearestDistance, originX + unit[0] * nearestDistance, originY + unit[1] * nearestDistance,
			originZ + unit[2] * nearestDistance, nearestAxis == 0 ? nearestSign : 0.0, nearestAxis == 1 ? nearestSign : 0.0, nearestAxis == 2 ? nearestSign : 0.0);
	}

	public function overlapBox(minX:Float, minY:Float, minZ:Float, maxX:Float, maxY:Float, maxZ:Float, out:Array<Collider3D>):Int {
		out.resize(0);
		for (collider in colliders) {
			if (!collider.isOn) {
				continue;
			}
			collider.refreshBounds();
			if (collider.minX < maxX && collider.maxX > minX && collider.minY < maxY && collider.maxY > minY && collider.minZ < maxZ && collider.maxZ > minZ) {
				out.push(collider);
			}
		}
		return out.length;
	}

	public function dispose():Void {
		bodies.resize(0);
		colliders.resize(0);
	}
}
