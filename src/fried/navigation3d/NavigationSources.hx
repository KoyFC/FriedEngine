package fried.navigation3d;

#if fried_editor
import fried.graphics3d.Rotation;
import fried.physics2d.BodyType;
import fried.physics3d.Body3D;
import fried.physics3d.Collider3D;
import fried.physics3d.Physics3DBackend;
import fried.scene.GameObject;
import fried.scene.Scene;
import fried.scene.Transform;
import fried.scene.Transform3D;

// Where an object is, in double precision: what a Transform3D keeps of the world is rounded, which would bake other bytes than fried_import does.
private typedef World = {
	var is3D:Bool;
	var position:Array<Float>;
	var angles:Array<Float>;
	var scale:Array<Float>;
}

private typedef SourceBody = {
	var isStatic:Bool;
	var world:World;
	var holder:Null<GameObject>;
}

// The solid shapes a scene is baked from in the editor's player, by the rules of tools/fried_import/navigation_bake.cpp and in its order, so both bake the same bytes: a change in one is a change in the other. Sixteen numbers each: the shape, the size and three rows of four of its matrix.
class NavigationSources {
	public static function gather(scene:Scene, mask:Int):Array<Float> {
		var out:Array<Float> = [];
		var isJolt = Physics3DBackend.usesJolt();
		for (index in 0...scene.root.childCount) {
			walk(scene.root.getChild(index), none(), true, null, isJolt, mask, out);
		}
		return out;
	}

	static function none():World {
		return {is3D: false, position: [0.0, 0.0, 0.0], angles: [0.0, 0.0, 0.0], scale: [1.0, 1.0, 1.0]};
	}

	// Transform3D.ensureWorld.
	static function worldOf(node:Transform, parent:World):World {
		var place = Std.downcast(node, Transform3D);
		var world = none();
		if (place == null) {
			return world;
		}
		world.is3D = true;
		var position = [place.x, place.y, place.z];
		var angles = [place.rotationX, place.rotationY, place.rotationZ];
		var scale = [place.scaleX, place.scaleY, place.scaleZ];
		var isTurned = parent.angles[0] != 0 || parent.angles[1] != 0 || parent.angles[2] != 0;
		var parentTurn:Array<Float> = [for (_ in 0...9) 0.0];
		Rotation.toMatrix(parent.angles[0], parent.angles[1], parent.angles[2], parentTurn);
		for (axis in 0...3) {
			world.scale[axis] = parent.scale[axis] * scale[axis];
			if (!isTurned) {
				world.position[axis] = parent.position[axis] + position[axis] * parent.scale[axis];
				world.angles[axis] = angles[axis];
			} else {
				world.position[axis] = parent.position[axis] + parentTurn[axis * 3] * (position[0] * parent.scale[0])
					+ parentTurn[axis * 3 + 1] * (position[1] * parent.scale[1]) + parentTurn[axis * 3 + 2] * (position[2] * parent.scale[2]);
			}
		}
		if (isTurned) {
			var own:Array<Float> = [for (_ in 0...9) 0.0];
			var turned:Array<Float> = [for (_ in 0...9) 0.0];
			Rotation.toMatrix(angles[0], angles[1], angles[2], own);
			Rotation.multiply(parentTurn, own, turned);
			Rotation.toAngles(turned, world.angles);
		}
		return world;
	}

	static function walk(node:Transform, parent:World, isParentActive:Bool, inherited:Null<SourceBody>, isJolt:Bool, mask:Int, out:Array<Float>):Void {
		var object = node.gameObject;
		var world = worldOf(node, parent);
		var isActive = isParentActive && object.active;
		var body = inherited;
		var own = object.getComponent(Body3D);
		if (own != null) {
			var holder = object.getComponent(Collider3D) != null ? object : null;
			for (index in 0...node.childCount) {
				if (holder == null && node.getChild(index).gameObject.getComponent(Collider3D) != null) {
					holder = node.getChild(index).gameObject;
				}
			}
			body = {isStatic: own.bodyType == BodyType.Static, world: world, holder: holder};
		}
		if (world.is3D && isActive && (body == null || body.isStatic)) {
			var first = object.getComponent(Collider3D);
			for (collider in object.getComponents(Collider3D)) {
				var isShapeOfBody = body != null && body.holder == object && collider == first;
				// Jolt gives a collider under a body that is not the body's shape no body of its own.
				if (isJolt && body != null && !isShapeOfBody) {
					continue;
				}
				if (!collider.enabled || collider.isTrigger || (collider.collisionLayer & mask) == 0 || world.scale[0] == 0.0 || world.scale[1] == 0.0
					|| world.scale[2] == 0.0) {
					continue;
				}
				add(collider, world, isShapeOfBody ? body.world : world, isJolt, out);
			}
		}
		for (index in 0...node.childCount) {
			walk(node.getChild(index), world, isActive, body, isJolt, mask, out);
		}
	}

	static function add(collider:Collider3D, world:World, turned:World, isJolt:Bool, out:Array<Float>):Void {
		var turn:Array<Float> = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
		// The kinematic backend ignores turns and takes every shape for its box.
		if (isJolt) {
			Rotation.toMatrix(turned.angles[0], turned.angles[1], turned.angles[2], turn);
		}
		var centerX = collider.centerX * world.scale[0];
		var centerY = collider.centerY * world.scale[1];
		var centerZ = collider.centerZ * world.scale[2];
		out.push(isJolt ? (cast collider.shape : Int) : 0);
		out.push(Math.abs(collider.sizeX * world.scale[0]));
		out.push(Math.abs(collider.sizeY * world.scale[1]));
		out.push(Math.abs(collider.sizeZ * world.scale[2]));
		for (row in 0...3) {
			for (column in 0...3) {
				out.push(turn[row * 3 + column]);
			}
			out.push(world.position[row] + turn[row * 3] * centerX + turn[row * 3 + 1] * centerY + turn[row * 3 + 2] * centerZ);
		}
	}
}
#end
