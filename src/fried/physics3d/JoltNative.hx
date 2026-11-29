package fried.physics3d;

import cpp.Float64;
import cpp.RawPointer;

// The jolt backend of the physics3d module, in meters and radians (native/modules/jolt/jolt_world.h). Handles are -1 where nothing was made, as on a platform that does not use the backend.
@:include("modules/jolt/jolt_world.h")
extern class JoltNative {
	@:native("fried_jph_world_create") static function worldCreate(gravityX:Float, gravityY:Float, gravityZ:Float):Int;

	@:native("fried_jph_world_destroy") static function worldDestroy(world:Int):Void;

	@:native("fried_jph_world_step") static function worldStep(world:Int, seconds:Float, collisionSteps:Int):Void;

	@:native("fried_jph_body_create") static function bodyCreate(world:Int, type:Int, x:Float, y:Float, z:Float, turn:RawPointer<Float64>, shape:RawPointer<Float64>,
		material:RawPointer<Float64>):Int;

	@:native("fried_jph_body_destroy") static function bodyDestroy(body:Int):Void;

	@:native("fried_jph_body_set_shape") static function bodySetShape(body:Int, shape:RawPointer<Float64>, material:RawPointer<Float64>):Void;

	@:native("fried_jph_body_set_transform") static function bodySetTransform(body:Int, x:Float, y:Float, z:Float, turn:RawPointer<Float64>):Void;

	@:native("fried_jph_body_get_transform") static function bodyGetTransform(body:Int, out:RawPointer<Float64>):Void;

	@:native("fried_jph_body_set_velocity") static function bodySetVelocity(body:Int, x:Float, y:Float, z:Float, angularX:Float, angularY:Float,
		angularZ:Float):Void;

	@:native("fried_jph_body_get_velocity") static function bodyGetVelocity(body:Int, out:RawPointer<Float64>):Void;

	@:native("fried_jph_body_set_options") static function bodySetOptions(body:Int, gravityScale:Float, fixedRotation:Int, bullet:Int, enabled:Int):Void;

	@:native("fried_jph_raycast") static function raycast(world:Int, originX:Float, originY:Float, originZ:Float, translationX:Float, translationY:Float,
		translationZ:Float, mask:cpp.UInt32, out:RawPointer<Float64>):Int;

	@:native("fried_jph_overlap_box") static function overlapBox(world:Int, minX:Float, minY:Float, minZ:Float, maxX:Float, maxY:Float, maxZ:Float,
		mask:cpp.UInt32, out:RawPointer<Int>, max:Int):Int;

	@:native("fried_jph_contact_events") static function contactEvents(world:Int, out:RawPointer<Int>, max:Int):Int;
}
