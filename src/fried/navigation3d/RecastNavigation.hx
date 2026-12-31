package fried.navigation3d;

import cpp.Float64;

class RecastNavigation implements NavigationBackend {
	// The longest path the native part writes.
	static inline var MAX_POINTS:Int = 1024;

	var handle:Int = -1;
	var start:Array<Float64> = [for (_ in 0...3) 0.0];
	var end:Array<Float64> = [for (_ in 0...3) 0.0];
	var result:Array<Float64> = [for (_ in 0...4) 0.0];
	var points:Array<Float64> = [for (_ in 0...MAX_POINTS * 3) 0.0];
	var partial:Array<Int> = [0];

	public function new() {}

	public function load(bytes:haxe.io.Bytes):Bool {
		destroy();
		if (bytes.length == 0) {
			return false;
		}
		handle = NavigationNative.load(cpp.Pointer.ofArray(bytes.getData()).raw, bytes.length);
		return handle >= 0;
	}

	public function destroy():Void {
		if (handle >= 0) {
			NavigationNative.destroy(handle);
			handle = -1;
		}
	}

	public function findPath(from:Array<Float>, to:Array<Float>, out:Array<Float>):Bool {
		read(from, start);
		read(to, end);
		out.resize(0);
		if (handle < 0) {
			return false;
		}
		var count = NavigationNative.findPath(handle, cpp.Pointer.ofArray(start).raw, cpp.Pointer.ofArray(end).raw, cpp.Pointer.ofArray(points).raw, MAX_POINTS,
			cpp.Pointer.ofArray(partial).raw);
		if (count <= 0) {
			return false;
		}
		write(points, count * 3, out);
		return partial[0] == 1;
	}

	public function nearest(point:Array<Float>, out:Array<Float>):Bool {
		read(point, start);
		out.resize(0);
		if (handle < 0 || NavigationNative.nearest(handle, cpp.Pointer.ofArray(start).raw, cpp.Pointer.ofArray(result).raw) != 1) {
			return false;
		}
		write(result, 3, out);
		return true;
	}

	public function raycast(from:Array<Float>, to:Array<Float>, out:Array<Float>):Bool {
		read(from, start);
		read(to, end);
		out.resize(0);
		if (handle < 0) {
			return false;
		}
		var found = NavigationNative.raycast(handle, cpp.Pointer.ofArray(start).raw, cpp.Pointer.ofArray(end).raw, cpp.Pointer.ofArray(result).raw);
		if (found < 0) {
			return false;
		}
		write(result, 4, out);
		return found == 1;
	}

	#if fried_editor
	public function bake(primitives:Array<Float>, settings:Array<Float>):Null<haxe.io.Bytes> {
		var count = Std.int(primitives.length / 16);
		var shapes:Array<Float64> = [for (value in primitives) value];
		var values:Array<Float64> = [for (value in settings) value];
		if (count == 0) {
			shapes.push(0.0);
		}
		var size = NavigationNative.bake(cpp.Pointer.ofArray(shapes).raw, count, cpp.Pointer.ofArray(values).raw);
		if (size < 0) {
			return null;
		}
		var bytes = haxe.io.Bytes.alloc(size);
		NavigationNative.bakeTake(cpp.Pointer.ofArray(bytes.getData()).raw);
		return bytes;
	}
	#end

	static function read(from:Array<Float>, into:Array<Float64>):Void {
		for (axis in 0...3) {
			into[axis] = from[axis];
		}
	}

	static function write(from:Array<Float64>, count:Int, out:Array<Float>):Void {
		out.resize(count);
		for (index in 0...count) {
			out[index] = from[index];
		}
	}
}
