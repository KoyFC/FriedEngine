package fried.scene.serialization;

#if fried_editor
import fried.Log;
import fried.io.Filesystem;

typedef LdtkLevel = {
	var name:String;
	var source:String;
	var scene:Dynamic;
}

// The levels of the project's LDtk files, converted as tools/fried_import converts them, for the editor's player, which reads the project's own folder. They are converted each time they are asked for, so a changed level, sidecar or prefab arrives the way a changed scene does.
class LdtkLevels {
	static var lastMessages:String = "";

	public static function all():{levels:Array<LdtkLevel>, errors:Array<String>} {
		var handle = LdtkNative.convertAssets(Filesystem.resolveAsset("game", "."));
		if (handle < 0) {
			return {levels: [], errors: []};
		}
		var size = LdtkNative.getSize(handle);
		var bytes = haxe.io.Bytes.alloc(size);
		LdtkNative.copy(handle, cpp.Pointer.ofArray(bytes.getData()).raw);
		LdtkNative.release(handle);
		var converted:Dynamic = haxe.Json.parse(bytes.toString());
		log(converted.warnings, converted.errors);
		return {levels: converted.levels, errors: converted.errors};
	}

	// The scene of the level with that name, or null when no project has one. A project with errors gives no levels, so they are thrown for a name that was not found.
	public static function find(name:String):Null<Dynamic> {
		var converted = all();
		for (level in converted.levels) {
			if (level.name == name) {
				return level.scene;
			}
		}
		if (converted.errors.length > 0) {
			throw 'No level $name could be converted. ${converted.errors.join(" ")}';
		}
		return null;
	}

	// What was said last is not said again, since every scene that is read may convert the projects.
	static function log(warnings:Array<String>, errors:Array<String>):Void {
		var messages = warnings.concat(errors).join("\n");
		if (messages == lastMessages) {
			return;
		}
		lastMessages = messages;
		for (warning in warnings) {
			Log.warn(warning);
		}
		for (error in errors) {
			Log.error(error);
		}
	}
}

@:include("ldtk/ldtk_native.h")
private extern class LdtkNative {
	@:native("fried_ldtk_convert_assets")
	static function convertAssets(assetRoot:cpp.ConstCharStar):Int;

	@:native("fried_ldtk_get_size")
	static function getSize(handle:Int):Int;

	@:native("fried_ldtk_copy")
	static function copy(handle:Int, out:cpp.RawPointer<cpp.UInt8>):Void;

	@:native("fried_ldtk_release")
	static function release(handle:Int):Void;
}
#end
