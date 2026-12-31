import haxe.io.Path;
import sys.FileSystem;

// Run from this folder with `haxe test.hxml`. native/ is built and run, which checks the bake and the queries of native/modules/recast.
class NavigationCasesTest {
	static function main() {
		var temporary = Sys.getEnv("TMPDIR");
		var checkout = haxe.crypto.Md5.encode(Sys.getCwd()).substr(0, 8);
		var work = Path.join([temporary == null ? "/tmp" : temporary, 'fried-navigation-cases-$checkout']);
		FileSystem.createDirectory(work);
		var test = Path.join([build("native", Path.join([work, "native"]), []), "navigation_test"]);
		Sys.exit(Sys.command(test, []) == 0 ? 0 : 1);
	}

	static function build(source:String, directory:String, options:Array<String>):String {
		var configure = ["-S", source, "-B", directory, "-DCMAKE_BUILD_TYPE=Release"].concat(options);
		for (arguments in [configure, ["--build", directory, "--parallel", "6"]]) {
			if (Sys.command("cmake", arguments) != 0) {
				Sys.exit(1);
			}
		}
		return directory;
	}
}
