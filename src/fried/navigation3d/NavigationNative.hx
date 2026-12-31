package fried.navigation3d;

import cpp.Float64;
import cpp.RawPointer;
import cpp.UInt8;

// The recast backend of the navigation3d module, in meters (native/modules/recast/navigation_world.h). Meshes are handles, -1 where none was loaded, as on a platform that does not use the backend. Only the editor's player bakes (native/modules/recast/navmesh_bake.h).
@:include("modules/recast/navigation_world.h")
#if fried_editor
@:include("modules/recast/navmesh_bake.h")
#end
extern class NavigationNative {
	@:native("fried_nav_load") static function load(data:RawPointer<UInt8>, size:Int):Int;

	@:native("fried_nav_destroy") static function destroy(nav:Int):Void;

	@:native("fried_nav_find_path") static function findPath(nav:Int, from:RawPointer<Float64>, to:RawPointer<Float64>, points:RawPointer<Float64>, maxPoints:Int,
		isPartial:RawPointer<Int>):Int;

	@:native("fried_nav_nearest") static function nearest(nav:Int, point:RawPointer<Float64>, out:RawPointer<Float64>):Int;

	@:native("fried_nav_raycast") static function raycast(nav:Int, from:RawPointer<Float64>, to:RawPointer<Float64>, out:RawPointer<Float64>):Int;

	#if fried_editor
	@:native("fried_nav_bake") static function bake(primitives:RawPointer<Float64>, count:Int, settings:RawPointer<Float64>):Int;

	@:native("fried_nav_bake_take") static function bakeTake(destination:RawPointer<UInt8>):Void;
	#end
}
