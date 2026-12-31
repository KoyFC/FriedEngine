package fried.navigation3d;

import fried.Log;
import fried.NativeError;
#if !fried_editor
import fried.io.Filesystem;
#end
import fried.scene.Component;
import fried.scene.Scene;

// The floor that can be walked on in its scene, which has one: the first in the order of the scene file. A game loads the scenes/<name>.navmesh that fried_import baked from the static colliders, and the editor's player bakes the same when the scene starts. The fields are what it is baked with.
@:serializable
@:allow(fried.navigation3d)
class NavigationMesh3D extends Component {
	// Meters, and degrees for the slope.
	public var agentRadius:Float;
	public var agentHeight:Float;
	public var maxClimb:Float;
	public var maxSlope:Float;
	public var cellSize:Float;
	public var cellHeight:Float;

	// The collision layers of the colliders that are baked.
	public var collisionMask:Int;

	var backend:Null<NavigationBackend>;
	var hasStarted:Bool = false;
	var hasWarned:Bool = false;

	#if fried_editor
	var baked:Null<haxe.io.Bytes>;
	var bakedScene:Null<Scene>;
	#end

	public function new() {
		super();
		agentRadius = 0.4;
		agentHeight = 1.8;
		maxClimb = 0.3;
		maxSlope = 45.0;
		cellSize = 0.2;
		cellHeight = 0.1;
		collisionMask = 1;
	}

	override function start():Void {
		hasStarted = true;
		load();
	}

	override function sceneEntered():Void {
		if (hasStarted) {
			load();
		}
	}

	override function sceneLeft():Void {
		unload();
	}

	override function onDestroy():Void {
		unload();
	}

	function load():Void {
		var scene = gameObject.scene;
		if (backend != null || scene == null || scene.root.gameObject.getComponentInChildren(NavigationMesh3D) != this) {
			return;
		}
		var made:Null<NavigationBackend> = NavigationFactory.make();
		if (made == null) {
			return;
		}
		var bytes = read(made, scene);
		if (bytes == null) {
			return;
		}
		if (!made.load(bytes)) {
			warn(NativeError.describe('navigation3d: the mesh of the scene ${scene.name} cannot be loaded, so no path is found in it'));
			return;
		}
		backend = made;
		Navigation3D.meshes.push(this);
	}

	function unload():Void {
		if (backend != null) {
			Navigation3D.meshes.remove(this);
			backend.destroy();
			backend = null;
		}
	}

	#if fried_editor
	// Kept for a scene that leaves and enters again, whose colliders may have moved by then.
	function read(made:NavigationBackend, scene:Scene):Null<haxe.io.Bytes> {
		if (bakedScene != scene) {
			bakedScene = scene;
			baked = made.bake(NavigationSources.gather(scene, collisionMask), [agentRadius, agentHeight, maxClimb, maxSlope, cellSize, cellHeight]);
			if (baked == null) {
				warn(NativeError.describe('navigation3d: the scene ${scene.name} has no floor to walk on, so no path is found in it'));
			}
		}
		return baked;
	}
	#else
	function read(made:NavigationBackend, scene:Scene):Null<haxe.io.Bytes> {
		var file = '${scene.file == null ? "scenes/" + scene.name : scene.file}.navmesh';
		var path = Filesystem.resolveAsset("game", file);
		if (!Filesystem.exists(path)) {
			warn('navigation3d: there is no $file, so no path is found in the scene ${scene.name}. It is written when the assets are imported, if the scene has a floor.');
			return null;
		}
		return Filesystem.readBytes(path);
	}
	#end

	function warn(message:String):Void {
		if (!hasWarned) {
			hasWarned = true;
			Log.warn(message);
		}
	}
}
