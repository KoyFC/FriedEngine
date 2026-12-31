package fried.scene;

import fried.graphics3d.Rotation;

// A transform with a position, a rotation in degrees about each axis and a scale on each, relative to the nearest Transform3D above it. It is left handed with y up and z forward, and turns about z, then x, then y.
//
// A 2D transform under it is placed as if it had no parent, since the plane of the screen is not part of the 3D world.
@:serializable
@:allow(fried.scene)
@:allow(fried.physics3d)
@:allow(fried.navigation3d)
class Transform3D extends Transform {
	public var x(default, set):Float;
	public var y(default, set):Float;
	public var z(default, set):Float;
	public var rotationX(default, set):Float;
	public var rotationY(default, set):Float;
	public var rotationZ(default, set):Float;
	public var scaleX(default, set):Float;
	public var scaleY(default, set):Float;
	public var scaleZ(default, set):Float;

	// Where the transform is in the world, the world's x and y being Transform's worldX and worldY.
	@:noSerialize public var worldZ(get, never):Float;
	@:noSerialize public var worldRotationX(get, never):Float;
	@:noSerialize public var worldRotationY(get, never):Float;
	@:noSerialize public var worldRotationZ(get, never):Float;
	@:noSerialize public var worldScaleZ(get, never):Float;

	var wz:Float;
	var wrx:Float;
	var wry:Float;
	var wrz:Float;
	var wsz:Float;

	// Whether the world rotation is zero and the world scale is one, which most transforms under a parent are, and which spares their children the sums of a turned or scaled one.
	var hasPlainTurn:Bool;
	var light:Null<Light>;
	var parent3D:Null<Transform3D>;

	static var parentTurn:Array<Float> = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
	static var ownTurn:Array<Float> = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
	static var worldTurn:Array<Float> = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
	static var angles:Array<Float> = [0.0, 0.0, 0.0];
	static var inverseTurn:Array<Float> = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];

	public function new(x:Float = 0.0, y:Float = 0.0, z:Float = 0.0) {
		super();
		this.x = x;
		this.y = y;
		this.z = z;
		rotationX = 0.0;
		rotationY = 0.0;
		rotationZ = 0.0;
		scaleX = 1.0;
		scaleY = 1.0;
		scaleZ = 1.0;
		wz = 0.0;
		wrx = 0.0;
		wry = 0.0;
		wrz = 0.0;
		wsz = 1.0;
		hasPlainTurn = true;
	}

	public function translate(dx:Float, dy:Float, dz:Float):Void {
		x += dx;
		y += dy;
		z += dz;
	}

	public function setScale(scale:Float):Void {
		scaleX = scale;
		scaleY = scale;
		scaleZ = scale;
	}

	// Whether no parent turns or scales this transform.
	function isParentPlain():Bool {
		var p = parent3D;
		if (p == null) {
			return true;
		}
		if (p.worldDirty) {
			p.ensureWorld();
		}
		return p.hasPlainTurn;
	}

	function hasParentScaledAway():Bool {
		var p = parent3D;
		return p != null && (p.worldScaleX == 0.0 || p.worldScaleY == 0.0 || p.worldScaleZ == 0.0);
	}

	// The opposite of the world position: sets the position that puts this transform there under its parents. Along an axis a parent has scaled to nothing it stays as it is, since no value would move it.
	function placeInWorld(atX:Float, atY:Float, atZ:Float):Void {
		if (isParentPlain()) {
			var parentX = worldX - x;
			var parentY = worldY - y;
			var parentZ = worldZ - z;
			x = atX - parentX;
			y = atY - parentY;
			z = atZ - parentZ;
			return;
		}
		var p = parent3D;
		var offsetX = atX - p.worldX;
		var offsetY = atY - p.worldY;
		var offsetZ = atZ - p.worldZ;
		Rotation.toMatrix(p.wrx, p.wry, p.wrz, inverseTurn);
		var alongX = inverseTurn[0] * offsetX + inverseTurn[3] * offsetY + inverseTurn[6] * offsetZ;
		var alongY = inverseTurn[1] * offsetX + inverseTurn[4] * offsetY + inverseTurn[7] * offsetZ;
		var alongZ = inverseTurn[2] * offsetX + inverseTurn[5] * offsetY + inverseTurn[8] * offsetZ;
		if (p.wsx != 0.0) {
			x = alongX / p.wsx;
		}
		if (p.wsy != 0.0) {
			y = alongY / p.wsy;
		}
		if (p.wsz != 0.0) {
			z = alongZ / p.wsz;
		}
	}

	// The same with a world turn too, a matrix as Rotation makes it.
	function placeTurnedInWorld(atX:Float, atY:Float, atZ:Float, turn:Array<Float>):Void {
		placeInWorld(atX, atY, atZ);
		var local = turn;
		var p = parent3D;
		if (!isParentPlain()) {
			Rotation.toMatrix(p.wrx, p.wry, p.wrz, inverseTurn);
			for (row in 0...3) {
				for (column in row + 1...3) {
					var swapped = inverseTurn[row * 3 + column];
					inverseTurn[row * 3 + column] = inverseTurn[column * 3 + row];
					inverseTurn[column * 3 + row] = swapped;
				}
			}
			Rotation.multiply(inverseTurn, turn, worldTurn);
			local = worldTurn;
		}
		Rotation.toAngles(local, angles);
		rotationX = angles[0];
		rotationY = angles[1];
		rotationZ = angles[2];
	}

	override function parentChanged():Void {
		super.parentChanged();
		parent3D = Std.downcast(parent, Transform3D);
	}

	override function isPlaced3D():Bool {
		return true;
	}

	// With a parent that is not turned or scaled, which is most of them, the world position is the parent's plus this one's, and the DS has no hardware floating point to spare.
	override function ensureWorld():Void {
		worldDirty = false;
		var p = parent3D;
		if (p == null) {
			wx = x;
			wy = y;
			wz = z;
			wrx = rotationX;
			wry = rotationY;
			wrz = rotationZ;
			wsx = scaleX;
			wsy = scaleY;
			wsz = scaleZ;
		} else {
			if (p.worldDirty) {
				p.ensureWorld();
			}
			if (p.hasPlainTurn) {
				wx = p.wx + x;
				wy = p.wy + y;
				wz = p.wz + z;
				wrx = rotationX;
				wry = rotationY;
				wrz = rotationZ;
				wsx = scaleX;
				wsy = scaleY;
				wsz = scaleZ;
			} else if (p.wrx == 0.0 && p.wry == 0.0 && p.wrz == 0.0) {
				wx = p.wx + x * p.wsx;
				wy = p.wy + y * p.wsy;
				wz = p.wz + z * p.wsz;
				wrx = rotationX;
				wry = rotationY;
				wrz = rotationZ;
				wsx = p.wsx * scaleX;
				wsy = p.wsy * scaleY;
				wsz = p.wsz * scaleZ;
			} else {
				Rotation.toMatrix(p.wrx, p.wry, p.wrz, parentTurn);
				var scaledX = x * p.wsx;
				var scaledY = y * p.wsy;
				var scaledZ = z * p.wsz;
				wx = p.wx + parentTurn[0] * scaledX + parentTurn[1] * scaledY + parentTurn[2] * scaledZ;
				wy = p.wy + parentTurn[3] * scaledX + parentTurn[4] * scaledY + parentTurn[5] * scaledZ;
				wz = p.wz + parentTurn[6] * scaledX + parentTurn[7] * scaledY + parentTurn[8] * scaledZ;
				Rotation.toMatrix(rotationX, rotationY, rotationZ, ownTurn);
				Rotation.multiply(parentTurn, ownTurn, worldTurn);
				Rotation.toAngles(worldTurn, angles);
				wrx = angles[0];
				wry = angles[1];
				wrz = angles[2];
				wsx = p.wsx * scaleX;
				wsy = p.wsy * scaleY;
				wsz = p.wsz * scaleZ;
			}
		}
		hasPlainTurn = wrx == 0.0 && wry == 0.0 && wrz == 0.0 && wsx == 1.0 && wsy == 1.0 && wsz == 1.0;
		if (light != null) {
			light.worldChanged();
		}
	}

	inline function get_worldZ():Float {
		if (worldDirty) {
			ensureWorld();
		}
		return wz;
	}

	inline function get_worldRotationX():Float {
		if (worldDirty) {
			ensureWorld();
		}
		return wrx;
	}

	inline function get_worldRotationY():Float {
		if (worldDirty) {
			ensureWorld();
		}
		return wry;
	}

	inline function get_worldRotationZ():Float {
		if (worldDirty) {
			ensureWorld();
		}
		return wrz;
	}

	inline function get_worldScaleZ():Float {
		if (worldDirty) {
			ensureWorld();
		}
		return wsz;
	}

	function set_x(value:Float):Float {
		x = value;
		markWorldDirty();
		return value;
	}

	function set_y(value:Float):Float {
		y = value;
		markWorldDirty();
		return value;
	}

	function set_z(value:Float):Float {
		z = value;
		markWorldDirty();
		return value;
	}

	function set_rotationX(value:Float):Float {
		rotationX = value;
		markWorldDirty();
		return value;
	}

	function set_rotationY(value:Float):Float {
		rotationY = value;
		markWorldDirty();
		return value;
	}

	function set_rotationZ(value:Float):Float {
		rotationZ = value;
		markWorldDirty();
		return value;
	}

	function set_scaleX(value:Float):Float {
		scaleX = value;
		markWorldDirty();
		return value;
	}

	function set_scaleY(value:Float):Float {
		scaleY = value;
		markWorldDirty();
		return value;
	}

	function set_scaleZ(value:Float):Float {
		scaleZ = value;
		markWorldDirty();
		return value;
	}
}
