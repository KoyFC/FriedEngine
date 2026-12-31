package fried.navigation3d;

// One navigation mesh in a backend's native part. Points are x, y and z in meters, and the arrays given to be written are the caller's, resized to what was found.
interface NavigationBackend {
	function load(bytes:haxe.io.Bytes):Bool;
	function destroy():Void;

	// Whether the path stops short of the target. out holds three numbers for each point, and nothing when there is no path.
	function findPath(from:Array<Float>, to:Array<Float>, out:Array<Float>):Bool;

	function nearest(point:Array<Float>, out:Array<Float>):Bool;

	// Whether an edge of the mesh is in the way. out holds the point reached and how far along it is.
	function raycast(from:Array<Float>, to:Array<Float>, out:Array<Float>):Bool;

	#if fried_editor
	// The bytes of a .navmesh file, or null with the native error captured. See NavigationSources for the primitives.
	function bake(primitives:Array<Float>, settings:Array<Float>):Null<haxe.io.Bytes>;
	#end
}
