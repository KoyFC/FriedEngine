// Prints what Haxe resolves the modules of a project.fried to, as the map fried_import writes into each profile.
class ResolveProbe {
	static function main() {
		var platforms:Dynamic = {};
		for (entry in fried.Modules.backendsByPlatform()) {
			if (!Reflect.hasField(platforms, entry.platform)) {
				Reflect.setField(platforms, entry.platform, {});
			}
			Reflect.setField(Reflect.field(platforms, entry.platform), entry.module, entry.backend);
		}
		Sys.println(haxe.Json.stringify(platforms));
	}
}
