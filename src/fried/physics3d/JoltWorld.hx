package fried.physics3d;

import cpp.Float64;
import fried.Application;
import fried.Log;
import fried.Project;
import fried.graphics3d.Rotation;
import fried.physics2d.BodyType;

// The Jolt world of a scene, which holds the bodies and colliders of the scene the way the kinematic world holds them in lists. Each fixed step it gives the world what the game changed, steps it, collects the contacts and writes the bodies back to their objects. Positions are in meters on both sides, and angles are degrees outside and radians inside.
//
// A collider is a body in Jolt. One with a Body3D is the shape of that body, and one without is a static body made where the collider is when it starts, which does not follow the object if it moves. A body is given and read back at its object's world position and rotation, so a parent the game moves carries it.
@:allow(fried.physics3d)
class JoltWorld implements PhysicsBackend3D {
	static inline var COLLISION_STEPS:Int = 1;
	static inline var MAX_EVENTS:Int = 256;
	static inline var DEGREES_TO_RADIANS:Float = 0.017453292519943295;
	static inline var RADIANS_TO_DEGREES:Float = 57.29577951308232;
	static inline var ALL_LAYERS:Int = -1;

	var world:Int;
	var isOff:Bool;
	var bodies:Array<Body3D> = [];
	var colliders:Map<Int, Collider3D> = new Map();
	var events:Array<Int> = [for (_ in 0...MAX_EVENTS * 3) 0];
	var overlaps:Array<Int> = [for (_ in 0...MAX_EVENTS) 0];
	var results:Array<Float64> = [for (_ in 0...7) 0.0];
	var transform:Array<Float64> = [for (_ in 0...12) 0.0];
	var velocity:Array<Float64> = [for (_ in 0...6) 0.0];
	var shapeValues:Array<Float64> = [for (_ in 0...7) 0.0];
	var material:Array<Float64> = [for (_ in 0...6) 0.0];
	var turn:Array<Float64> = [for (_ in 0...9) 0.0];
	var matrix:Array<Float> = [for (_ in 0...9) 0.0];

	public function new() {
		world = JoltNative.worldCreate(Project.physics3dGravityX(), Project.physics3dGravityY(), Project.physics3dGravityZ());
		isOff = world < 0;
		if (isOff) {
			Log.warn('physics3d: jolt is not used on ${Application.platformName}, so its bodies do nothing.');
		}
	}

	public function addBody(body:Body3D):Void {
		if (isOff) {
			return;
		}
		var target = body.target;
		var collider = body.collider;
		fillShape(collider, target);
		fillMaterial(collider);
		writeTurn(target.worldRotationX, target.worldRotationY, target.worldRotationZ);
		body.handle = JoltNative.bodyCreate(world, cast body.bodyType, target.worldX, target.worldY, target.worldZ, cpp.Pointer.ofArray(turn).raw,
			cpp.Pointer.ofArray(shapeValues).raw, cpp.Pointer.ofArray(material).raw);
		if (body.handle < 0) {
			return;
		}
		readBack(body);
		body.wasOn = body.isOn;
		setOptions(body);
		JoltNative.bodySetVelocity(body.handle, body.velocityX, body.velocityY, body.velocityZ, body.angularVelocityX * DEGREES_TO_RADIANS,
			body.angularVelocityY * DEGREES_TO_RADIANS, body.angularVelocityZ * DEGREES_TO_RADIANS);
		bodies.push(body);
		collider.body = body;
		collider.handle = body.handle;
		colliders.set(body.handle, collider);
	}

	public function removeBody(body:Body3D):Void {
		bodies.remove(body);
		if (body.handle >= 0) {
			colliders.remove(body.handle);
			if (body.collider != null) {
				body.collider.handle = -1;
			}
			JoltNative.bodyDestroy(body.handle);
			body.handle = -1;
		}
	}

	public function addCollider(collider:Collider3D):Void {
		if (isOff) {
			return;
		}
		var body = collider.gameObject.getComponentInParent(Body3D);
		if (body != null) {
			collider.body = body;
			return;
		}
		buildStatic(collider);
	}

	public function removeCollider(collider:Collider3D):Void {
		for (body in bodies) {
			body.contacts.remove(collider);
		}
		if (collider.body == null && collider.handle >= 0) {
			colliders.remove(collider.handle);
			JoltNative.bodyDestroy(collider.handle);
			collider.handle = -1;
		}
	}

	public function rebuildCollider(collider:Collider3D):Void {
		if (collider.handle < 0) {
			return;
		}
		if (collider.body == null) {
			removeCollider(collider);
			buildStatic(collider);
			return;
		}
		fillShape(collider, collider.body.target);
		fillMaterial(collider);
		JoltNative.bodySetShape(collider.handle, cpp.Pointer.ofArray(shapeValues).raw, cpp.Pointer.ofArray(material).raw);
	}

	function buildStatic(collider:Collider3D):Void {
		var place = collider.place;
		// A shape scaled to nothing has no volume.
		if (place.worldScaleX == 0.0 || place.worldScaleY == 0.0 || place.worldScaleZ == 0.0) {
			return;
		}
		fillShape(collider, place);
		fillMaterial(collider);
		writeTurn(place.worldRotationX, place.worldRotationY, place.worldRotationZ);
		collider.handle = JoltNative.bodyCreate(world, cast BodyType.Static, place.worldX, place.worldY, place.worldZ, cpp.Pointer.ofArray(turn).raw,
			cpp.Pointer.ofArray(shapeValues).raw, cpp.Pointer.ofArray(material).raw);
		if (collider.handle >= 0) {
			colliders.set(collider.handle, collider);
		}
	}

	// A kinematic body moves by its velocity and is stopped by what it meets, as it is on the kinematic backend, so it is a dynamic one that gravity does not pull and that does not turn. A Jolt kinematic body would pass through the static colliders instead.
	function setOptions(body:Body3D):Void {
		var isKinematic = body.bodyType == BodyType.Kinematic;
		JoltNative.bodySetOptions(body.handle, isKinematic ? 0.0 : body.gravityScale, isKinematic || body.fixedRotation ? 1 : 0, body.bullet ? 1 : 0,
			body.isOn ? 1 : 0);
	}

	// The shape of the collider as seven numbers, with its box scaled by the world and its center from the origin of the body that holds it, which is the origin of `origin`.
	function fillShape(collider:Collider3D, origin:fried.scene.Transform3D):Void {
		var place = collider.place;
		shapeValues[0] = cast collider.shape;
		shapeValues[1] = Math.abs(collider.sizeX * place.worldScaleX);
		shapeValues[2] = Math.abs(collider.sizeY * place.worldScaleY);
		shapeValues[3] = Math.abs(collider.sizeZ * place.worldScaleZ);
		var isOwn = origin == place;
		var offsetX = isOwn ? 0.0 : place.worldX - origin.worldX;
		var offsetY = isOwn ? 0.0 : place.worldY - origin.worldY;
		var offsetZ = isOwn ? 0.0 : place.worldZ - origin.worldZ;
		// The offset is given in the body's own frame, which turns with the body.
		if (!isOwn && (origin.worldRotationX != 0.0 || origin.worldRotationY != 0.0 || origin.worldRotationZ != 0.0)) {
			Rotation.toMatrix(origin.worldRotationX, origin.worldRotationY, origin.worldRotationZ, matrix);
			var alongX = matrix[0] * offsetX + matrix[3] * offsetY + matrix[6] * offsetZ;
			var alongY = matrix[1] * offsetX + matrix[4] * offsetY + matrix[7] * offsetZ;
			offsetZ = matrix[2] * offsetX + matrix[5] * offsetY + matrix[8] * offsetZ;
			offsetX = alongX;
			offsetY = alongY;
		}
		shapeValues[4] = offsetX + collider.centerX * place.worldScaleX;
		shapeValues[5] = offsetY + collider.centerY * place.worldScaleY;
		shapeValues[6] = offsetZ + collider.centerZ * place.worldScaleZ;
	}

	// What the object stores is rounded, so what the next step compares against is read back from it.
	function readBack(body:Body3D):Void {
		var target = body.target;
		body.lastX = target.worldX;
		body.lastY = target.worldY;
		body.lastZ = target.worldZ;
		body.lastRotationX = target.worldRotationX;
		body.lastRotationY = target.worldRotationY;
		body.lastRotationZ = target.worldRotationZ;
	}

	// The turn of the angles in `turn`, as the native layer reads it.
	function writeTurn(x:Float, y:Float, z:Float):Void {
		Rotation.toMatrix(x, y, z, matrix);
		for (index in 0...9) {
			turn[index] = matrix[index];
		}
	}

	function fillMaterial(collider:Collider3D):Void {
		material[0] = collider.density;
		material[1] = collider.friction;
		material[2] = collider.restitution;
		material[3] = collider.isTrigger ? 1.0 : 0.0;
		material[4] = collider.collisionLayer;
		material[5] = collider.collisionMask;
	}

	public function step(delta:Float):Void {
		if (isOff || world < 0) {
			return;
		}
		for (body in bodies) {
			push(body);
		}
		JoltNative.worldStep(world, delta, COLLISION_STEPS);
		var count = JoltNative.contactEvents(world, cpp.Pointer.ofArray(events).raw, MAX_EVENTS * 3);
		for (index in 0...count) {
			var first = colliders.get(events[index * 3]);
			var second = colliders.get(events[index * 3 + 1]);
			if (first != null && second != null) {
				var isBegin = events[index * 3 + 2] == 1;
				touched(first, second, isBegin);
				touched(second, first, isBegin);
			}
		}
		for (body in bodies) {
			pull(body);
		}
	}

	function touched(collider:Collider3D, other:Collider3D, isBegin:Bool):Void {
		var body = collider.body;
		if (body == null) {
			return;
		}
		if (isBegin) {
			if (body.contacts.indexOf(other) < 0) {
				body.contacts.push(other);
			}
		} else {
			body.contacts.remove(other);
		}
	}

	// Gives the world what the game changed since the last step: where the object was moved to, and the velocity it left in the fields.
	function push(body:Body3D):Void {
		if (body.isOn != body.wasOn) {
			body.wasOn = body.isOn;
			setOptions(body);
		}
		if (!body.isOn) {
			return;
		}
		var target = body.target;
		if (target.worldX != body.lastX || target.worldY != body.lastY || target.worldZ != body.lastZ || target.worldRotationX != body.lastRotationX
			|| target.worldRotationY != body.lastRotationY || target.worldRotationZ != body.lastRotationZ) {
			writeTurn(target.worldRotationX, target.worldRotationY, target.worldRotationZ);
			JoltNative.bodySetTransform(body.handle, target.worldX, target.worldY, target.worldZ, cpp.Pointer.ofArray(turn).raw);
		}
		if (body.bodyType != BodyType.Static) {
			JoltNative.bodySetVelocity(body.handle, body.velocityX, body.velocityY, body.velocityZ, body.angularVelocityX * DEGREES_TO_RADIANS,
				body.angularVelocityY * DEGREES_TO_RADIANS, body.angularVelocityZ * DEGREES_TO_RADIANS);
		}
	}

	// Moves the object to where the world put the body, and reads the velocity back.
	function pull(body:Body3D):Void {
		if (!body.isOn || body.bodyType == BodyType.Static) {
			return;
		}
		JoltNative.bodyGetTransform(body.handle, cpp.Pointer.ofArray(transform).raw);
		for (index in 0...9) {
			matrix[index] = transform[3 + index];
		}
		body.target.placeTurnedInWorld(transform[0], transform[1], transform[2], matrix);
		readBack(body);
		JoltNative.bodyGetVelocity(body.handle, cpp.Pointer.ofArray(velocity).raw);
		body.velocityX = velocity[0];
		body.velocityY = velocity[1];
		body.velocityZ = velocity[2];
		body.angularVelocityX = velocity[3] * RADIANS_TO_DEGREES;
		body.angularVelocityY = velocity[4] * RADIANS_TO_DEGREES;
		body.angularVelocityZ = velocity[5] * RADIANS_TO_DEGREES;
	}

	public function raycast(originX:Float, originY:Float, originZ:Float, directionX:Float, directionY:Float, directionZ:Float,
			maxDistance:Float):Null<RaycastHit3D> {
		if (isOff) {
			return null;
		}
		var length = Math.sqrt(directionX * directionX + directionY * directionY + directionZ * directionZ);
		var reach = maxDistance / length;
		var hit = JoltNative.raycast(world, originX, originY, originZ, directionX * reach, directionY * reach, directionZ * reach, ALL_LAYERS,
			cpp.Pointer.ofArray(results).raw);
		var collider = colliders.get(hit);
		if (collider == null) {
			return null;
		}
		return new RaycastHit3D(collider, results[6] * maxDistance, results[0], results[1], results[2], results[3], results[4], results[5]);
	}

	public function overlapBox(minX:Float, minY:Float, minZ:Float, maxX:Float, maxY:Float, maxZ:Float, out:Array<Collider3D>):Int {
		out.resize(0);
		if (isOff) {
			return 0;
		}
		var count = JoltNative.overlapBox(world, minX, minY, minZ, maxX, maxY, maxZ, ALL_LAYERS, cpp.Pointer.ofArray(overlaps).raw, overlaps.length);
		for (index in 0...count) {
			var collider = colliders.get(overlaps[index]);
			if (collider != null) {
				out.push(collider);
			}
		}
		return out.length;
	}

	public function dispose():Void {
		if (world >= 0) {
			JoltNative.worldDestroy(world);
			world = -1;
		}
		bodies.resize(0);
		colliders.clear();
	}
}
