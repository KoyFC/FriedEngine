package fried;

import haxe.macro.Expr;
#if macro
import haxe.macro.Context;
#end

// What the engine's modules (modules.json) are set to in project.fried, for each platform. A module has backends that do not run on every platform; the build keeps the code of the backends some platform uses and the scenes drop what a platform does not use.
class Modules {
	#if macro
	static final platforms = ["pc", "vita", "switch", "3ds", "nds", "cg50", "web", "android"];
	static var manifestData:Dynamic;
	static var resolvedData:Map<String, Map<String, String>>;
	static var projectData:Map<String, String>;
	static var isChecking:Bool = false;

	static function manifest():Dynamic {
		if (manifestData == null) {
			var project = Context.resolvePath("fried/Project.hx");
			var path = haxe.io.Path.join([haxe.io.Path.directory(project), "..", "..", "modules.json"]);
			try {
				manifestData = haxe.Json.parse(sys.io.File.getContent(path));
			} catch (e:Dynamic) {
				Context.fatalError('The module manifest $path cannot be read: $e', Context.currentPos());
			}
		}
		return manifestData;
	}

	static function moduleData(module:String):Dynamic {
		return Reflect.field(manifest(), module);
	}

	static function backendsOf(module:String):Dynamic {
		return Reflect.field(moduleData(module), "backends");
	}

	static function sorted(names:Array<String>):Array<String> {
		names.sort(Reflect.compare);
		return names;
	}

	// Every module after the one it requires, the order fried_import resolves them in too.
	static function moduleNames():Array<String> {
		var ordered:Array<String> = [];
		function add(module:String) {
			if (ordered.indexOf(module) >= 0) {
				return;
			}
			var required:Null<String> = Reflect.field(moduleData(module), "requires");
			if (required != null) {
				add(required);
			}
			ordered.push(module);
		}
		for (module in sorted(Reflect.fields(manifest()))) {
			add(module);
		}
		return ordered;
	}

	static function isMap(value:Dynamic):Bool {
		return Reflect.isObject(value) && !Std.isOfType(value, Array) && !Std.isOfType(value, String);
	}

	static function runsOn(backend:Dynamic, platform:String):Bool {
		var allowed:Dynamic = Reflect.field(backend, "platforms");
		return allowed == "all" || (Std.isOfType(allowed, Array) && (allowed : Array<String>).indexOf(platform) >= 0);
	}

	static function choicesOf(node:Dynamic, place:String):Map<String, String> {
		var choices = new Map<String, String>();
		var modules:Dynamic = node == null ? null : Reflect.field(node, "modules");
		if (modules == null) {
			return choices;
		}
		if (!isMap(modules)) {
			Context.error('project.fried gives "$place" as something other than a map of module names to backends.', Context.currentPos());
		}
		for (module in sorted(Reflect.fields(modules))) {
			if (!Reflect.hasField(manifest(), module)) {
				Context.error('project.fried gives "$place" the module "$module", which is not one of: ${sorted(Reflect.fields(manifest())).join(", ")}.', Context.currentPos());
			}
			var name:Dynamic = Reflect.field(modules, module);
			if (!Std.isOfType(name, String)) {
				Context.error('project.fried gives "$place.$module" as something other than a backend name.', Context.currentPos());
			}
			var backends = backendsOf(module);
			var backend:Dynamic = Reflect.field(backends, name);
			if (backend == null) {
				Context.error('project.fried gives "$place.$module" the backend "$name", which is not one of: ${sorted(Reflect.fields(backends)).join(", ")}.', Context.currentPos());
			}
			if (Reflect.field(backend, "planned") == true) {
				Context.error('project.fried gives "$place.$module" the backend "$name", which is planned and cannot be chosen yet.', Context.currentPos());
			}
			choices.set(module, name);
		}
		return choices;
	}

	// The platforms the project declares, which are every platform when it does not say.
	static function declaredPlatforms(project:Dynamic):Array<String> {
		var declared:Dynamic = Reflect.field(project, "platforms");
		if (Std.isOfType(declared, Array)) {
			return [for (name in (declared : Array<Dynamic>)) Std.string(name)];
		}
		if (Reflect.isObject(declared) && !Std.isOfType(declared, String)) {
			return Reflect.fields(declared);
		}
		return platforms.copy();
	}

	static function isAppProject(project:Dynamic):Bool {
		if (!Reflect.hasField(project, "type")) {
			return false;
		}
		var type:Dynamic = Reflect.field(project, "type");
		if (type != "game" && type != "app") {
			var text = Std.isOfType(type, String) ? (type : String) : haxe.Json.stringify(type);
			Context.error('project.fried gives "type" the value "$text", which is not one of: game, app.', Context.currentPos());
		}
		return type == "app";
	}

	// What each module is for the project as a whole, which is "none" for one that is off: that is the same on every platform.
	static function projectChoices(project:Dynamic, shared:Map<String, String>):Map<String, String> {
		var isApp = isAppProject(project);
		var choices = new Map<String, String>();
		for (module in moduleNames()) {
			var name:String = shared.exists(module) ? shared.get(module) : isApp && Reflect.hasField(backendsOf(module), "none") ? "none" : Reflect.field(moduleData(module),
				"default");
			var required:Null<String> = Reflect.field(moduleData(module), "requires");
			if (required != null && choices.get(required) == "none") {
				if (shared.exists(module) && name != "none") {
					Context.error('project.fried: $module: $name needs $required, which is off. Turn $required on, or set "modules.$module" to none.', Context.currentPos());
				}
				name = "none";
			}
			choices.set(module, name);
		}
		return choices;
	}

	// The backend of every module on each platform the project declares: the platform's own choice, else the project's, else none for an app, else the module's default.
	public static function resolved():Map<String, Map<String, String>> {
		if (resolvedData != null) {
			return resolvedData;
		}
		resolvedData = new Map();
		projectData = new Map();
		if (!Project.projectExists()) {
			return resolvedData;
		}
		var project:Dynamic = Project.read();
		var shared = choicesOf(project, "modules");
		projectData = projectChoices(project, shared);
		var profiles:Dynamic = Reflect.field(project, "platforms");
		for (platform in sorted(declaredPlatforms(project))) {
			var own = isMap(profiles) ? choicesOf(Reflect.field(profiles, platform), 'platforms.$platform.modules') : new Map<String, String>();
			var chosen = new Map<String, String>();
			for (module in moduleNames()) {
				var place = 'platforms.$platform.modules';
				if (own.get(module) == "none") {
					Context.error('project.fried: $module: none is for the whole project. Move it from "$place" to "modules".', Context.currentPos());
				}
				if (projectData.get(module) == "none") {
					if (own.exists(module)) {
						Context.error('project.fried: $module is off for the whole project. Turn it on in "modules" before choosing its backend in "$place".', Context.currentPos());
					}
					chosen.set(module, "none");
					continue;
				}
				var fallback:String = Reflect.field(moduleData(module), "default");
				var name = own.exists(module) ? own.get(module) : shared.exists(module) ? shared.get(module) : fallback;
				if (!own.exists(module) && !runsOn(Reflect.field(backendsOf(module), name), platform)) {
					name = fallback;
				}
				if (!runsOn(Reflect.field(backendsOf(module), name), platform)) {
					Context.error('project.fried: $module: $name does not run on $platform. Set "$place.$module" to $fallback.', Context.currentPos());
				}
				chosen.set(module, name);
			}
			resolvedData.set(platform, chosen);
		}
		return resolvedData;
	}

	// Whether project.fried turns the module off, whatever the platform. The API docs document every module.
	public static function isOff(module:String):Bool {
		resolved();
		return !Context.defined("doc-gen") && projectData.get(module) == "none";
	}

	// The components that only exist while their module is on.
	static function componentsOf(module:String):Array<String> {
		var names:Dynamic = Reflect.field(moduleData(module), "components");
		return Std.isOfType(names, Array) ? names : [];
	}

	// The module and backend a component belongs to, if it belongs to one.
	public static function ownerOf(component:String):Null<{module:String, backend:String}> {
		for (module in Reflect.fields(manifest())) {
			var backends = backendsOf(module);
			for (backend in Reflect.fields(backends)) {
				for (list in ["components", "classes"]) {
					var names:Dynamic = Reflect.field(Reflect.field(backends, backend), list);
					if (Std.isOfType(names, Array) && (names : Array<String>).indexOf(component) >= 0) {
						return {module: module, backend: backend};
					}
				}
			}
		}
		return null;
	}

	static function isUsedAnywhere(module:String, backend:String):Bool {
		for (chosen in resolved()) {
			if (chosen.get(module) == backend) {
				return true;
			}
		}
		return false;
	}

	// Whether the build does not register the component, because its module is off or no platform of the project uses its backend.
	public static function isLeftOutOfBuild(component:String):Bool {
		if (!Context.defined("fried_editor")) {
			for (module in Reflect.fields(manifest())) {
				if (componentsOf(module).indexOf(component) >= 0 && isOff(module)) {
					return true;
				}
			}
		}
		return isBackendLeftOut(component);
	}

	// Whether the build leaves out the code of the class's backend (never when generating the API docs, which document every backend), because no platform of the project uses it. Only a backend with a native part of its own is left out: the others are used by the engine itself.
	static function isBackendLeftOut(component:String):Bool {
		var owner = ownerOf(component);
		if (owner == null || Context.defined("fried_editor") || Context.defined("doc-gen") || !Project.projectExists()) {
			return false;
		}
		var backend = Reflect.field(backendsOf(owner.module), owner.backend);
		return Reflect.hasField(backend, "native") && !isUsedAnywhere(owner.module, owner.backend);
	}

	static function isDegraded(module:String, backend:String, platform:String):Bool {
		var degraded:Dynamic = Reflect.field(Reflect.field(backendsOf(module), backend), "degraded");
		return degraded != null && Reflect.hasField(degraded, platform);
	}

	// Whether the build holds the code of a backend: some platform of the project uses it, or the editor, which plays as any of them.
	public static function isInBuild(module:String, backend:String):Bool {
		return Context.defined("fried_editor") || Context.defined("doc-gen") || isUsedAnywhere(module, backend);
	}

	// A class of a backend that no platform uses has no native code to run on, so a game that names one is refused here and not by the linker. So is the game's use of a module that is off.
	public static function checkGenerated():Void {
		if (isChecking) {
			return;
		}
		isChecking = true;
		resolved();
		Context.onGenerate(function(types) {
			if (!Context.defined("fried_editor") && !Context.defined("doc-gen")) {
				ModuleUses.check(types, moduleNames().filter(isOff), manifest());
			}
			for (type in types) {
				switch (type) {
					case TInst(reference, _):
						var classType = reference.get();
						if (classType.pack.length > 0 && classType.pack[0] == "fried" && isBackendLeftOut(classType.name)) {
							var owner = ownerOf(classType.name);
							if (!isOff(owner.module)) {
								Context.error('${classType.name} belongs to ${owner.module}: ${owner.backend}, which no platform in project.fried uses. Add it to "modules", or remove its uses.',
									classType.pos);
							}
						}
					default:
				}
			}
		});
	}
	#end

	// Has the build checked for what project.fried leaves out, from a place every program goes through.
	public static macro function check():Expr {
		checkGenerated();
		return macro {};
	}

	// The expression while the module is on, and nothing while project.fried turns it off, in the editor too.
	public static macro function ifOn(module:String, expr:Expr):Expr {
		return isOff(module) ? macro {} : expr;
	}

	// Whether the build holds the code of a backend: some platform of the project uses it, or the editor, which plays as any of them.
	public static macro function usesBackend(module:String, backend:String):Expr {
		return macro $v{isInBuild(module, backend)};
	}

	// The backend of each module on each platform the project declares.
	public static macro function backendsByPlatform():Expr {
		var entries = [];
		for (platform => chosen in resolved()) {
			for (module => backend in chosen) {
				entries.push({platform: platform, module: module, backend: backend});
			}
		}
		return macro $v{entries};
	}

	// The components of the modules that are off, which no platform has, declared or not.
	public static macro function offComponents():Expr {
		var names:Array<String> = [];
		for (module in moduleNames()) {
			if (isOff(module)) {
				names = names.concat(componentsOf(module));
			}
		}
		return names.length > 0 ? macro $v{names} : macro ([] : Array<String>);
	}

	// For each platform the project declares, the components of the backends it does not use there, and of the modules that are off.
	public static macro function leftOutByPlatform():Expr {
		var entries = [];
		for (platform => chosen in resolved()) {
			var names = [];
			for (module in Reflect.fields(manifest())) {
				if (chosen.get(module) == "none") {
					names = names.concat(componentsOf(module));
				}
				var backends = backendsOf(module);
				for (backend in Reflect.fields(backends)) {
					var components:Dynamic = Reflect.field(Reflect.field(backends, backend), "components");
					var isUsed = chosen.get(module) == backend && !isDegraded(module, backend, platform);
					if (!isUsed && Std.isOfType(components, Array)) {
						names = names.concat(components);
					}
				}
			}
			entries.push({platform: platform, names: names});
		}
		return macro $v{entries};
	}

	// The manifest as the editor reads it, with the backend each declared platform uses.
	public static macro function describe():Expr {
		var chosen = [for (platform => modules in resolved()) {platform: platform, modules: [for (module => backend in modules) {module: module, backend: backend}]}];
		var owners:Array<{name:String, module:String, backend:String}> = [];
		for (module in Reflect.fields(manifest())) {
			var backends = backendsOf(module);
			for (backend in Reflect.fields(backends)) {
				for (list in ["components", "classes"]) {
					var names:Dynamic = Reflect.field(Reflect.field(backends, backend), list);
					if (Std.isOfType(names, Array)) {
						for (name in (names : Array<String>)) {
							owners.push({name: name, module: module, backend: backend});
						}
					}
				}
			}
		}
		return macro {manifest: $v{haxe.Json.stringify(manifest())}, chosen: $v{chosen}, owners: $v{owners}};
	}
}
