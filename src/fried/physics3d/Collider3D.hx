package fried.physics3d;

import fried.scene.Component;
import fried.scene.Transform3D;

// A solid shape in the 3D world that Physics3D finds, a box by default. A body is stopped by the solid colliders whose layer its mask names, and a trigger is one that stops nothing and is only reported. Its box is centered on the object's position plus the center, and a collider without a Body3D is a static solid.
//
// A sphere is as wide as the shortest side of the box, and a capsule and a cylinder stand upright, as tall as sizeY and as wide as the shorter of sizeX and sizeZ. The kinematic backend uses the box of every shape.
@:serializable
@:allow(fried.physics3d)
class Collider3D extends Component {
	public var sizeX(default, set):Float;
	public var sizeY(default, set):Float;
	public var sizeZ(default, set):Float;

	// Where the middle of the box is from the object's position, in the object's units.
	public var centerX(default, set):Float;
	public var centerY(default, set):Float;
	public var centerZ(default, set):Float;

	public var collisionLayer:Int;
	public var collisionMask:Int;
	public var isTrigger:Bool;

	public var shape(default, set):ShapeType3D;

	// What only a rigid body world uses.
	public var density:Float;
	public var friction:Float;
	public var restitution:Float;

	var place:Transform3D;
	var world:PhysicsBackend3D;
	var body:Body3D;
	var handle:Int = -1;

	// The box in the world, worked out by refreshBounds.
	var minX:Float;
	var minY:Float;
	var minZ:Float;
	var maxX:Float;
	var maxY:Float;
	var maxZ:Float;

	public function new(sizeX:Float = 1.0, sizeY:Float = 1.0, sizeZ:Float = 1.0) {
		super();
		this.sizeX = sizeX;
		this.sizeY = sizeY;
		this.sizeZ = sizeZ;
		centerX = 0.0;
		centerY = 0.0;
		centerZ = 0.0;
		collisionLayer = 1;
		collisionMask = 1;
		isTrigger = false;
		shape = ShapeType3D.Box;
		density = 1.0;
		friction = 0.5;
		restitution = 0.0;
	}

	override function awake():Void {
		place = need(Transform3D);
	}

	override function start():Void {
		world = Physics3DBackend.of(gameObject.scene);
		world.addCollider(this);
	}

	override function onDestroy():Void {
		if (world != null) {
			world.removeCollider(this);
		}
	}

	public function overlaps(other:Collider3D):Bool {
		if (other == null || other == this) {
			return false;
		}
		refreshBounds();
		other.refreshBounds();
		return minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY && minZ < other.maxZ && maxZ > other.minZ;
	}

	inline function overlapsBounds(other:Collider3D):Bool {
		return minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY && minZ < other.maxZ && maxZ > other.minZ;
	}

	public function containsPoint(x:Float, y:Float, z:Float):Bool {
		refreshBounds();
		return x >= minX && x < maxX && y >= minY && y < maxY && z >= minZ && z < maxZ;
	}

	// The box in the world, ignoring the turn of the object, which is what the kinematic backend tests.
	function refreshBounds():Void {
		var halfX = Math.abs(sizeX * place.worldScaleX) * 0.5;
		var halfY = Math.abs(sizeY * place.worldScaleY) * 0.5;
		var halfZ = Math.abs(sizeZ * place.worldScaleZ) * 0.5;
		var middleX = place.worldX + centerX * place.worldScaleX;
		var middleY = place.worldY + centerY * place.worldScaleY;
		var middleZ = place.worldZ + centerZ * place.worldScaleZ;
		minX = middleX - halfX;
		maxX = middleX + halfX;
		minY = middleY - halfY;
		maxY = middleY + halfY;
		minZ = middleZ - halfZ;
		maxZ = middleZ + halfZ;
	}

	function changed():Void {
		if (world != null) {
			world.rebuildCollider(this);
		}
	}

	function set_sizeX(value:Float):Float {
		sizeX = value;
		changed();
		return value;
	}

	function set_sizeY(value:Float):Float {
		sizeY = value;
		changed();
		return value;
	}

	function set_sizeZ(value:Float):Float {
		sizeZ = value;
		changed();
		return value;
	}

	function set_centerX(value:Float):Float {
		centerX = value;
		changed();
		return value;
	}

	function set_centerY(value:Float):Float {
		centerY = value;
		changed();
		return value;
	}

	function set_centerZ(value:Float):Float {
		centerZ = value;
		changed();
		return value;
	}

	function set_shape(value:ShapeType3D):ShapeType3D {
		shape = value;
		changed();
		return value;
	}
}
