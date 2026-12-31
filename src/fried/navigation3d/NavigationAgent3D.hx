package fried.navigation3d;

import fried.physics3d.Body3D;
import fried.scene.Component;
import fried.scene.Transform3D;

// Walks its object along the floor of its scene's NavigationMesh3D. With a Body3D on the object it sets the body's horizontal velocity in each fixed step and leaves the vertical one alone; without one it moves the Transform3D, keeping it as high above the floor as it was when the path was found. Distances to the path are horizontal ones.
@:serializable
@:allow(fried.navigation3d)
class NavigationAgent3D extends Component {
	// How close a point of the path is for the agent to be at it.
	static inline var REACHED:Float = 0.05;

	// Meters a second.
	public var speed:Float;

	// How far from the end of the path the agent stops.
	public var stoppingDistance:Float;

	@:noSerialize public var hasPath(default, null):Bool;

	// Whether the last path found stops short of its destination.
	@:noSerialize public var isPathPartial(default, null):Bool;

	var place:Transform3D;
	var body:Null<Body3D>;
	var path:Array<Float> = [];
	var next:Int = 0;
	var heightAboveFloor:Float = 0.0;
	var origin:Array<Float> = [0.0, 0.0, 0.0];
	var target:Array<Float> = [0.0, 0.0, 0.0];
	var ground:Array<Float> = [];

	public function new() {
		super();
		speed = 3.5;
		stoppingDistance = 0.1;
		hasPath = false;
		isPathPartial = false;
	}

	override function awake():Void {
		place = need(Transform3D);
	}

	// Without a path to the destination, or before the scene's mesh is loaded, the agent stops and hasPath stays false.
	public function setDestination(x:Float, y:Float, z:Float):Void {
		origin[0] = place.worldX;
		origin[1] = place.worldY;
		origin[2] = place.worldZ;
		target[0] = x;
		target[1] = y;
		target[2] = z;
		var scene = gameObject.scene;
		var isPartial = scene != null && Navigation3D.findPath(scene, origin, target, path);
		if (scene == null || path.length == 0) {
			stop();
			return;
		}
		body = gameObject.getComponent(Body3D);
		heightAboveFloor = body == null && Navigation3D.nearestPoint(scene, origin, ground) ? origin[1] - ground[1] : 0.0;
		next = path.length > 3 ? 3 : 0;
		isPathPartial = isPartial;
		hasPath = true;
	}

	public function stop():Void {
		if (hasPath) {
			arrive();
		}
		isPathPartial = false;
	}

	override function sceneLeft():Void {
		stop();
	}

	override function fixedUpdate(delta:Float):Void {
		if (!hasPath || delta <= 0.0) {
			return;
		}
		var x = place.worldX;
		var z = place.worldZ;
		var offsetX = path[next] - x;
		var offsetZ = path[next + 2] - z;
		var distance = Math.sqrt(offsetX * offsetX + offsetZ * offsetZ);
		while (next + 3 < path.length && distance <= REACHED) {
			next += 3;
			offsetX = path[next] - x;
			offsetZ = path[next + 2] - z;
			distance = Math.sqrt(offsetX * offsetX + offsetZ * offsetZ);
		}
		var short = next + 3 >= path.length ? Math.max(stoppingDistance, 0.0) : 0.0;
		if (next + 3 >= path.length && distance <= short + REACHED) {
			arrive();
			return;
		}
		var travel = Math.min(Math.max(speed, 0.0) * delta, distance - short);
		var stepX = offsetX / distance * travel;
		var stepZ = offsetZ / distance * travel;
		if (body != null) {
			body.velocityX = stepX / delta;
			body.velocityZ = stepZ / delta;
			return;
		}
		var height = place.worldY;
		origin[0] = x + stepX;
		origin[1] = height - heightAboveFloor;
		origin[2] = z + stepZ;
		if (Navigation3D.nearestPoint(gameObject.scene, origin, ground)) {
			height = ground[1] + heightAboveFloor;
		}
		place.placeInWorld(x + stepX, height, z + stepZ);
	}

	function arrive():Void {
		hasPath = false;
		if (body != null) {
			body.velocityX = 0.0;
			body.velocityZ = 0.0;
		}
	}
}
