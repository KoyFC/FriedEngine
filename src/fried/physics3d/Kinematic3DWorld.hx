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
		var dx = body.velocityX * delta;
		var dy = body.velocityY * delta;
		var dz = body.velocityZ * delta;
		if (body.collider.isTrigger) {
			target.translate(dx, dy, dz);
			collectOverlaps(body, false);
			return;
		}
		if (dx != 0.0) {
			target.x += dx;
			body.isBlockedX = stopAgainstSolids(body, 0, dx > 0.0);
		}
		if (dy != 0.0) {
			target.y += dy;
			body.isBlockedY = stopAgainstSolids(body, 1, dy > 0.0);
		}
		if (dz != 0.0) {
			target.z += dz;
			body.isBlockedZ = stopAgainstSolids(body, 2, dz > 0.0);
		}
		collectOverlaps(body, true);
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

	// Backs the object out of the deepest solid it ran into along an axis, which leaves it touching and not short of it.
	function stopAgainstSolids(body:Body3D, axis:Int, isPositive:Bool):Bool {
		var collider = body.collider;
		collider.refreshBounds();
		var depth = 0.0;
		for (other in colliders) {
			if (!isCandidate(body, other) || other.isTrigger) {
				continue;
			}
			other.refreshBounds();
			if (!collider.overlapsBounds(other)) {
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
		if (depth <= 0.0) {
			return false;
		}
		var back = isPositive ? -depth : depth;
		switch (axis) {
			case 0:
				body.target.x += back;
			case 1:
				body.target.y += back;
			case _:
				body.target.z += back;
		}
		return true;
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
