package fried.scene.serialization;

#if macro
import haxe.macro.Context;

typedef LdtkProject = {
	var levels:Array<String>;
	var hasSolids:Bool;
}

// What the macros need of the LDtk projects under assets/scenes while the game compiles: the names of their levels and whether they have colliders. tools/fried_import converts them, with the same rules for which files count, and reports what is wrong in them.
class LdtkProjects {
	// A compilation server keeps statics from one build to the next, so what was read is kept by the state of the files it came from.
	static var cache:Map<String, {stamp:String, project:LdtkProject}> = new Map();

	public static function list():Array<LdtkProject> {
		var paths:Array<String> = [];
		find(Project.scenesDirectory(), paths);
		paths.sort(Reflect.compare);
		return [for (path in paths) load(path)];
	}

	static function load(path:String):LdtkProject {
		var stamp = "";
		for (file in [path, path + ".import"]) {
			depend(file);
			if (sys.FileSystem.exists(file)) {
				var stat = sys.FileSystem.stat(file);
				stamp += '${stat.mtime.getTime()} ${stat.size};';
			}
		}
		var known = cache.get(path);
		if (known == null || known.stamp != stamp) {
			known = {stamp: stamp, project: read(path)};
			cache.set(path, known);
		}
		return known.project;
	}

	static function find(directory:String, paths:Array<String>):Void {
		if (!sys.FileSystem.exists(directory)) {
			return;
		}
		for (entry in sys.FileSystem.readDirectory(directory)) {
			var path = haxe.io.Path.join([directory, entry]);
			if (sys.FileSystem.isDirectory(path)) {
				// LDtk keeps its own copies of a project in a backups folder.
				if (entry != "backups") {
					find(path, paths);
				}
			} else if (StringTools.endsWith(entry.toLowerCase(), ".ldtk")) {
				paths.push(path);
			}
		}
	}

	// A compilation server builds again what comes from a file that changed.
	static function depend(path:String):Void {
		var module = Context.getLocalModule();
		if (module != "" && sys.FileSystem.exists(path)) {
			Context.registerModuleDependency(module, path);
		}
	}

	static function read(path:String):LdtkProject {
		var project:Dynamic = try {
			var text = sys.io.File.getContent(path);
			haxe.Json.parse(StringTools.startsWith(text, "\uFEFF") ? text.substr(1) : text);
		} catch (error:Dynamic) {
			Context.fatalError('The LDtk project $path cannot be read: $error', Context.currentPos());
		}
		var levels:Array<String> = [];
		addLevels(project, levels);
		for (world in listOf(project, "worlds")) {
			addLevels(world, levels);
		}
		var sidecar = path + ".import";
		var settings:Dynamic = null;
		if (sys.FileSystem.exists(sidecar)) {
			try {
				settings = fried.io.Yaml.parse(sys.io.File.getContent(sidecar), sidecar);
			} catch (error:Dynamic) {
				Context.fatalError('The LDtk sidecar $sidecar cannot be read: $error', Context.currentPos());
			}
		}
		var solid:Dynamic = Reflect.isObject(settings) ? Reflect.field(settings, "solid") : null;
		return {levels: levels, hasSolids: Reflect.isObject(solid) && Reflect.fields(solid).length > 0};
	}

	static function addLevels(owner:Dynamic, levels:Array<String>):Void {
		for (level in listOf(owner, "levels")) {
			var name:Dynamic = Reflect.isObject(level) ? Reflect.field(level, "identifier") : null;
			if (Std.isOfType(name, String)) {
				levels.push(name);
			}
		}
	}

	static function listOf(owner:Dynamic, field:String):Array<Dynamic> {
		var found:Dynamic = Reflect.isObject(owner) ? Reflect.field(owner, field) : null;
		return Std.isOfType(found, Array) ? found : [];
	}
}
#end
