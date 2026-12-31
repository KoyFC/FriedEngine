package fried.navigation3d;

import fried.scene.Scene;

// Questions about the navigation mesh of a scene, which its NavigationMesh3D loads. A point is an array of x, y and z in the world, and what is found is written into the caller's array.
@:allow(fried.navigation3d)
class Navigation3D {
	static var meshes:Array<NavigationMesh3D> = [];

	// The path along the floor between the points of the mesh closest to from and to. out holds three numbers for each point where it turns, and nothing when there is no path. Returns whether it stops short of the target.
	public static function findPath(scene:Scene, from:Array<Float>, to:Array<Float>, out:Array<Float>):Bool {
		var mesh = meshOf(scene);
		if (mesh == null) {
			out.resize(0);
			return false;
		}
		return mesh.findPath(from, to, out);
	}

	// The point of the mesh closest to the one given, if there is one near it.
	public static function nearestPoint(scene:Scene, point:Array<Float>, out:Array<Float>):Bool {
		var mesh = meshOf(scene);
		if (mesh == null) {
			out.resize(0);
			return false;
		}
		return mesh.nearest(point, out);
	}

	// Walks along the floor from one point towards another, and returns whether an edge of the mesh is in the way. out holds x, y and z of the point reached and how far along it is, from 0 to 1, and nothing when from is off the mesh or there is none.
	public static function raycast(scene:Scene, from:Array<Float>, to:Array<Float>, out:Array<Float>):Bool {
		var mesh = meshOf(scene);
		if (mesh == null) {
			out.resize(0);
			return false;
		}
		return mesh.raycast(from, to, out);
	}

	static function meshOf(scene:Scene):Null<NavigationBackend> {
		for (mesh in meshes) {
			if (mesh.gameObject.scene == scene) {
				return mesh.backend;
			}
		}
		return null;
	}
}
