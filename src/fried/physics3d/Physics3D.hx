package fried.physics3d;

import fried.Log;
import fried.scene.Scene;

// Questions about the 3D world of a scene, answered by whichever backend its platform runs. A box is given by its center and size.
class Physics3D {
	public static function overlapPoint(scene:Scene, x:Float, y:Float, z:Float, ?ignore:Collider3D):Null<Collider3D> {
		return overlapBox(scene, x, y, z, 0.0, 0.0, 0.0, ignore);
	}

	public static function overlapBox(scene:Scene, centerX:Float, centerY:Float, centerZ:Float, sizeX:Float, sizeY:Float, sizeZ:Float, ?ignore:Collider3D):Null<Collider3D> {
		var found:Array<Collider3D> = [];
		if (overlapBoxAll(scene, centerX, centerY, centerZ, sizeX, sizeY, sizeZ, found, ignore) == 0) {
			return null;
		}
		return found[0];
	}

	public static function overlapCollider(scene:Scene, collider:Collider3D):Null<Collider3D> {
		if (collider == null || scene == null) {
			return null;
		}
		collider.refreshBounds();
		return overlapBox(scene, (collider.minX + collider.maxX) * 0.5, (collider.minY + collider.maxY) * 0.5, (collider.minZ + collider.maxZ) * 0.5,
			collider.maxX - collider.minX, collider.maxY - collider.minY, collider.maxZ - collider.minZ, collider);
	}

	public static function overlapBoxAll(scene:Scene, centerX:Float, centerY:Float, centerZ:Float, sizeX:Float, sizeY:Float, sizeZ:Float,
			results:Array<Collider3D>, ?ignore:Collider3D):Int {
		results.resize(0);
		var world = Physics3DBackend.of(scene);
		if (world == null) {
			return 0;
		}
		var halfX = Math.abs(sizeX) * 0.5;
		var halfY = Math.abs(sizeY) * 0.5;
		var halfZ = Math.abs(sizeZ) * 0.5;
		world.overlapBox(centerX - halfX, centerY - halfY, centerZ - halfZ, centerX + halfX, centerY + halfY, centerZ + halfZ, results);
		if (ignore != null) {
			results.remove(ignore);
		}
		return results.length;
	}

	public static function raycast(scene:Scene, originX:Float, originY:Float, originZ:Float, directionX:Float, directionY:Float, directionZ:Float,
			maxDistance:Float, ?ignore:Collider3D):Null<RaycastHit3D> {
		if (directionX == 0.0 && directionY == 0.0 && directionZ == 0.0) {
			Log.warn("A ray with no direction points nowhere, so the cast was skipped.");
			return null;
		}
		var world = Physics3DBackend.of(scene);
		if (world == null || maxDistance <= 0.0) {
			return null;
		}
		var found = world.raycast(originX, originY, originZ, directionX, directionY, directionZ, maxDistance);
		return found != null && found.collider == ignore ? null : found;
	}
}
