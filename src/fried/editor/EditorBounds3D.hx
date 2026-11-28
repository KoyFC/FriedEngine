package fried.editor;

#if fried_editor
import fried.graphics3d.Rotation;
import fried.scene.Camera3D;
import fried.scene.GameObject;
import fried.scene.MeshRenderer;
import fried.scene.Transform3D;

// Where an object with a Transform3D lands on the frame through the editor's 3D camera: the box a click on it is tested against, its distance and its origin. It also gives, in the world, what the editor draws and drags a gizmo from: the middle of its mesh, the turn and scale of its parent, which its x, y and z are in the space of, and its own turn.
class EditorBounds3D {
	static inline var MARKER_SIZE:Float = 16.0;

	static var turn:Array<Float> = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
	static var parentTurn:Array<Float> = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];

	// Null when the object's origin is nearer than the camera's near plane.
	public static function of(object:GameObject, node:Transform3D, camera:Camera3D, width:Float, height:Float):Null<Dynamic> {
		if (!camera.project(node.worldX, node.worldY, node.worldZ, width, height)) {
			return null;
		}
		var originX = camera.projectedX;
		var originY = camera.projectedY;
		var depth = camera.projectedDepth;

		var left = originX - MARKER_SIZE / 2;
		var top = originY - MARKER_SIZE / 2;
		var right = originX + MARKER_SIZE / 2;
		var bottom = originY + MARKER_SIZE / 2;
		var centerX = node.worldX;
		var centerY = node.worldY;
		var centerZ = node.worldZ;
		Rotation.toMatrix(node.worldRotationX, node.worldRotationY, node.worldRotationZ, turn);
		var box:Null<Array<Float>> = null;
		var instance = object.getComponent(MeshRenderer);
		if (instance != null && instance.mesh != null) {
			var mesh = instance.mesh;
			var sx = node.worldScaleX;
			var sy = node.worldScaleY;
			var sz = node.worldScaleZ;
			box = [
				Math.min(mesh.minX * sx, mesh.maxX * sx),
				Math.min(mesh.minY * sy, mesh.maxY * sy),
				Math.min(mesh.minZ * sz, mesh.maxZ * sz),
				Math.max(mesh.minX * sx, mesh.maxX * sx),
				Math.max(mesh.minY * sy, mesh.maxY * sy),
				Math.max(mesh.minZ * sz, mesh.maxZ * sz)
			];
			var isFirst = true;
			for (corner in 0...8) {
				var x = ((corner & 1) != 0 ? mesh.maxX : mesh.minX) * node.worldScaleX;
				var y = ((corner & 2) != 0 ? mesh.maxY : mesh.minY) * node.worldScaleY;
				var z = ((corner & 4) != 0 ? mesh.maxZ : mesh.minZ) * node.worldScaleZ;
				var worldX = node.worldX + turn[0] * x + turn[1] * y + turn[2] * z;
				var worldY = node.worldY + turn[3] * x + turn[4] * y + turn[5] * z;
				var worldZ = node.worldZ + turn[6] * x + turn[7] * y + turn[8] * z;
				if (!camera.project(worldX, worldY, worldZ, width, height)) {
					continue;
				}
				if (isFirst) {
					left = camera.projectedX;
					right = left;
					top = camera.projectedY;
					bottom = top;
					isFirst = false;
				} else {
					left = Math.min(left, camera.projectedX);
					right = Math.max(right, camera.projectedX);
					top = Math.min(top, camera.projectedY);
					bottom = Math.max(bottom, camera.projectedY);
				}
			}
			var middleX = (mesh.minX + mesh.maxX) / 2 * node.worldScaleX;
			var middleY = (mesh.minY + mesh.maxY) / 2 * node.worldScaleY;
			var middleZ = (mesh.minZ + mesh.maxZ) / 2 * node.worldScaleZ;
			centerX = node.worldX + turn[0] * middleX + turn[1] * middleY + turn[2] * middleZ;
			centerY = node.worldY + turn[3] * middleX + turn[4] * middleY + turn[5] * middleZ;
			centerZ = node.worldZ + turn[6] * middleX + turn[7] * middleY + turn[8] * middleZ;
		}

		var parent = Std.downcast(node.parent, Transform3D);
		var parentScale = [1.0, 1.0, 1.0];
		if (parent != null) {
			Rotation.toMatrix(parent.worldRotationX, parent.worldRotationY, parent.worldRotationZ, parentTurn);
			parentScale = [parent.worldScaleX, parent.worldScaleY, parent.worldScaleZ];
		} else {
			Rotation.toMatrix(0.0, 0.0, 0.0, parentTurn);
		}

		return {
			id: object.id,
			x: left,
			y: top,
			width: right - left,
			height: bottom - top,
			depth: depth,
			originX: originX,
			originY: originY,
			worldX: node.worldX,
			worldY: node.worldY,
			worldZ: node.worldZ,
			centerX: centerX,
			centerY: centerY,
			centerZ: centerZ,
			parentTurn: parentTurn.copy(),
			parentScale: parentScale,
			turn: turn.copy(),
			box: box
		};
	}
}
#end
