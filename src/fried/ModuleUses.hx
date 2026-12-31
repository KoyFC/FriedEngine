package fried;

#if macro
import haxe.macro.Compiler;
import haxe.macro.Context;
import haxe.macro.Expr.Position;
import haxe.macro.PositionTools;
import haxe.macro.Type;
import haxe.macro.TypedExprTools;

using StringTools;

// Looks in the program's own code, which is whatever is neither the engine's nor Haxe's, for what belongs to a module that is off, and reports each use where it is. What the engine itself names does not count, since Context.onGenerate sees it before dead code elimination drops it.
class ModuleUses {
	static var offModules:Array<String>;
	static var manifest:Dynamic;
	static var reported:Map<String, Bool>;

	public static function check(types:Array<Type>, off:Array<String>, modules:Dynamic):Void {
		if (off.length == 0) {
			return;
		}
		offModules = off;
		manifest = modules;
		reported = new Map();
		checkEntry();
		var standard = Compiler.getConfiguration().stdPath;
		for (type in types) {
			switch (type) {
				case TInst(reference, _):
					var declared = reference.get();
					if (isOwn(declared.pack, declared.pos, standard)) {
						checkClass(declared);
					}
				case TEnum(reference, _):
					var declared = reference.get();
					if (isOwn(declared.pack, declared.pos, standard)) {
						for (constructor in declared.constructs) {
							checkType(constructor.type, constructor.pos);
						}
					}
				case TType(reference, _):
					var declared = reference.get();
					if (isOwn(declared.pack, declared.pos, standard)) {
						checkType(declared.type, declared.pos);
					}
				case TAbstract(reference, _):
					var declared = reference.get();
					if (isOwn(declared.pack, declared.pos, standard)) {
						checkType(declared.type, declared.pos);
					}
				default:
			}
		}
	}

	static function isOwn(pack:Array<String>, pos:Position, standard:Array<String>):Bool {
		if (pack.length > 0 && ["fried", "haxe", "sys", "cpp"].indexOf(pack[0]) >= 0) {
			return false;
		}
		var file = Context.getPosInfos(pos).file;
		for (path in standard) {
			// The class path of the working directory is listed with the others as an empty one.
			if (path != "" && file.startsWith(path)) {
				return false;
			}
		}
		return true;
	}

	// fried.Entry, which starts scenes, is named by build.hxml and not by any code.
	static function checkEntry():Void {
		var main = Compiler.getConfiguration().mainClass;
		if (offModules.indexOf("scenes") >= 0 && main != null && main.pack.join(".") == "fried" && main.name == "Entry") {
			Context.error('project.fried turns scenes off, and fried.Entry, the main of this program, starts scenes. Write your own Main and name it with -main in build.hxml, or set "modules.scenes" to native.',
				Context.currentPos());
		}
	}

	static function checkClass(declared:ClassType):Void {
		if (declared.superClass != null) {
			checkName(declared.superClass.t.toString(), declared.pos);
			for (parameter in declared.superClass.params) {
				checkType(parameter, declared.pos);
			}
		}
		for (implemented in declared.interfaces) {
			checkName(implemented.t.toString(), declared.pos);
			for (parameter in implemented.params) {
				checkType(parameter, declared.pos);
			}
		}
		var fields = declared.fields.get().concat(declared.statics.get());
		if (declared.constructor != null) {
			fields.push(declared.constructor.get());
		}
		for (field in fields) {
			// The expression first, so that a use is reported on its own line rather than on the field's.
			var body = field.expr();
			if (body != null) {
				checkExpr(body);
			}
			checkType(field.type, field.pos);
		}
		if (declared.init != null) {
			checkExpr(declared.init);
		}
	}

	static function checkExpr(expr:TypedExpr):Void {
		TypedExprTools.iter(expr, checkExpr);
		switch (expr.expr) {
			case TTypeExpr(module):
				checkModuleType(module, expr.pos);
			case TNew(reference, parameters, _):
				checkName(reference.toString(), expr.pos);
				for (parameter in parameters) {
					checkType(parameter, expr.pos);
				}
			case TVar(variable, _):
				checkType(variable.t, expr.pos);
			case TFunction(declared):
				for (argument in declared.args) {
					checkType(argument.v.t, expr.pos);
				}
				checkType(declared.t, expr.pos);
			case TCast(_, module) if (module != null):
				checkModuleType(module, expr.pos);
			case TTry(_, catches):
				for (caught in catches) {
					checkType(caught.v.t, caught.expr.pos);
				}
			default:
		}
		checkType(expr.t, expr.pos);
	}

	static function checkModuleType(module:ModuleType, pos:Position):Void {
		switch (module) {
			case TClassDecl(reference):
				checkName(reference.toString(), pos);
			case TEnumDecl(reference):
				checkName(reference.toString(), pos);
			case TTypeDecl(reference):
				checkName(reference.toString(), pos);
			case TAbstract(reference):
				checkName(reference.toString(), pos);
		}
	}

	static function checkType(type:Type, pos:Position):Void {
		var parameters:Array<Type> = switch (type) {
			case TInst(reference, parameters):
				checkName(reference.toString(), pos);
				parameters;
			case TEnum(reference, parameters):
				checkName(reference.toString(), pos);
				parameters;
			case TType(reference, parameters):
				checkName(reference.toString(), pos);
				parameters;
			case TAbstract(reference, parameters):
				checkName(reference.toString(), pos);
				parameters;
			case TFun(arguments, result):
				[for (argument in arguments) argument.t].concat([result]);
			case TAnonymous(anonymous):
				[for (field in anonymous.get().fields) field.type];
			case TDynamic(inner) if (inner != null):
				[inner];
			case TMono(reference):
				var bound = reference.get();
				bound == null ? [] : [bound];
			case TLazy(get):
				[get()];
			default:
				[];
		}
		for (parameter in parameters) {
			checkType(parameter, pos);
		}
	}

	// The module that is off which a type belongs to, by its package. fried.Bootstrap is outside them all and starts scenes.
	static function offModuleOf(path:String):Null<String> {
		for (module in offModules) {
			if (module == "scenes" && path == "fried.Bootstrap") {
				return module;
			}
			var packages:Null<Array<String>> = Reflect.field(Reflect.field(manifest, module), "packages");
			if (packages != null && Lambda.exists(packages, name -> path.startsWith(name + "."))) {
				return module;
			}
		}
		return null;
	}

	// The module's default, or for one that is off by default a backend that turns it on.
	static function backendToTurnOn(module:String):String {
		var data:Dynamic = Reflect.field(manifest, module);
		var backends:Dynamic = Reflect.field(data, "backends");
		var names = [Reflect.field(data, "default")].concat(Reflect.fields(backends));
		for (name in names) {
			var backend:Dynamic = Reflect.field(backends, name);
			if (Reflect.field(backend, "off") != true && Reflect.field(backend, "planned") != true) {
				return name;
			}
		}
		return names[0];
	}

	static function checkName(path:String, pos:Position):Void {
		var module = offModuleOf(path);
		if (module == null) {
			return;
		}
		var name = path.substr(path.lastIndexOf(".") + 1).replace("_Impl_", "");
		var place = PositionTools.toLocation(pos);
		var key = '$name ${place.file} ${place.range.start.line}';
		if (reported.exists(key)) {
			return;
		}
		reported.set(key, true);
		var needed = [];
		var required:Null<String> = module;
		while (required != null && offModules.indexOf(required) >= 0) {
			needed.unshift('"modules.$required" to ${backendToTurnOn(required)}');
			required = Reflect.field(Reflect.field(manifest, required), "requires");
		}
		Context.reportError('$name belongs to $module, which is off in project.fried. Set ${needed.join(" and ")}, or remove its uses.', pos);
	}
}
#end
