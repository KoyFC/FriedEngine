package fried.physics3d;

class RaycastHit3D {
	public var collider(default, null):Collider3D;
	public var distance(default, null):Float;
	public var x(default, null):Float;
	public var y(default, null):Float;
	public var z(default, null):Float;
	public var normalX(default, null):Float;
	public var normalY(default, null):Float;
	public var normalZ(default, null):Float;

	@:allow(fried.physics3d)
	function new(collider:Collider3D, distance:Float, x:Float, y:Float, z:Float, normalX:Float, normalY:Float, normalZ:Float) {
		this.collider = collider;
		this.distance = distance;
		this.x = x;
		this.y = y;
		this.z = z;
		this.normalX = normalX;
		this.normalY = normalY;
		this.normalZ = normalZ;
	}
}
