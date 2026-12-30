import fried.scene.serialization.SceneBinary;
import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;

// Run from this folder with `haxe test.hxml`. A case is a folder with an asset root in assets/, which fried_import imports, what it prints in expected.txt, none when there is no such file, and the scenes of its LDtk projects by name in expected.json, none when there is no such file. A case named error-* must fail. modules.json, when a case has one, is the backends its platform uses. `-D accept` writes what is got as what is expected, to be read before it is committed.
class LdtkCasesTest {
	static var failures = 0;

	static function main() {
		var temporary = Sys.getEnv("TMPDIR");
		var checkout = haxe.crypto.Md5.encode(Sys.getCwd()).substr(0, 8);
		var work = Path.join([temporary == null ? "/tmp" : temporary, 'fried-ldtk-cases-$checkout']);
		FileSystem.createDirectory(work);
		var importer = Sys.getEnv("FRIED_IMPORT");
		if (importer == null) {
			importer = buildImporter(work);
		}

		var cases = FileSystem.readDirectory(".").filter(f -> FileSystem.isDirectory(f));
		cases.sort(Reflect.compare);
		for (name in cases) {
			check(importer, name, Path.join([work, "out", name]));
		}
		Sys.println('${cases.length} LDtk cases, $failures failed');
		Sys.exit(failures == 0 ? 0 : 1);
	}

	static function buildImporter(work:String):String {
		var build = Path.join([work, "importer"]);
		for (arguments in [["-S", "../fried_import", "-B", build, "-DCMAKE_BUILD_TYPE=Release"], ["--build", build, "--parallel", "6"]]) {
			if (Sys.command("cmake", arguments) != 0) {
				Sys.exit(1);
			}
		}
		return Path.join([build, "fried_import"]);
	}

	static function remove(path:String):Void {
		if (!FileSystem.exists(path)) {
			return;
		}
		if (!FileSystem.isDirectory(path)) {
			FileSystem.deleteFile(path);
			return;
		}
		for (entry in FileSystem.readDirectory(path)) {
			remove(Path.join([path, entry]));
		}
		FileSystem.deleteDirectory(path);
	}

	static function filesUnder(path:String):Array<String> {
		if (!FileSystem.exists(path)) {
			return [];
		}
		if (!FileSystem.isDirectory(path)) {
			return [path];
		}
		var found = [];
		for (entry in FileSystem.readDirectory(path)) {
			found = found.concat(filesUnder(Path.join([path, entry])));
		}
		return found;
	}

	static function check(importer:String, name:String, out:String):Void {
		remove(out);
		var assets = FileSystem.fullPath('$name/assets');
		var arguments = ["--platform", "pc", "--in", assets, "--out", out];
		if (FileSystem.exists('$name/modules.json')) {
			arguments = arguments.concat(["--modules", '$name/modules.json', "--modules-manifest", "../../modules.json"]);
		}
		var process = new Process(importer, arguments);
		var errors = process.stderr.readAll().toString();
		var code = process.exitCode();
		process.close();
		var printed = StringTools.rtrim(StringTools.replace(StringTools.replace(errors, "\r", ""), assets + "/", ""));

		var scenes:Dynamic = {};
		var written = filesUnder(out);
		var handMade = [for (file in filesUnder(assets)) Path.withoutDirectory(file).split(".scene.")];
		for (file in written) {
			if (~/\.(ldtk|ldtkl|import)$/.match(file)) {
				fail(name, "an asset that is not one to ship", "nothing", file);
			}
			var scene = Path.withoutExtension(Path.withoutDirectory(file));
			if (Path.extension(file) == "fscene" && !Lambda.exists(handMade, parts -> parts.length == 2 && parts[0] == scene)) {
				if (Path.directory(file) != Path.join([out, "scenes"])) {
					fail(name, "where a level is written", Path.join([out, "scenes"]), Path.directory(file));
				}
				Reflect.setField(scenes, scene, SceneBinary.decode(File.getBytes(file), file));
			}
		}

		#if accept
		save('$name/expected.txt', printed == "" ? null : printed + "\n");
		save('$name/expected.json', Reflect.fields(scenes).length == 0 ? null : Json.stringify(sorted(scenes), null, "\t") + "\n");
		#end

		var wanted = FileSystem.exists('$name/expected.txt') ? StringTools.rtrim(StringTools.replace(File.getContent('$name/expected.txt'), "\r", "")) : "";
		if (printed != wanted) {
			fail(name, "what it prints", wanted, printed);
		}
		if ((code != 0) != StringTools.startsWith(name, "error-")) {
			fail(name, "the exit code", StringTools.startsWith(name, "error-") ? "a failure" : "0", '$code');
		}
		var expected:Dynamic = FileSystem.exists('$name/expected.json') ? Json.parse(File.getContent('$name/expected.json')) : {};
		if (!YamlCorpusTest.same(scenes, expected)) {
			fail(name, "the scenes", Json.stringify(expected), Json.stringify(scenes));
		}
	}

	#if accept
	static function save(path:String, content:Null<String>):Void {
		if (content != null) {
			File.saveContent(path, content);
		} else if (FileSystem.exists(path)) {
			FileSystem.deleteFile(path);
		}
	}

	static function sorted(value:Dynamic):Dynamic {
		if (Std.isOfType(value, Array)) {
			return [for (item in (value : Array<Dynamic>)) sorted(item)];
		}
		if (Std.isOfType(value, String) || !Reflect.isObject(value)) {
			return value;
		}
		var fields = Reflect.fields(value);
		fields.sort(Reflect.compare);
		var result:Dynamic = {};
		for (field in fields) {
			Reflect.setField(result, field, sorted(Reflect.field(value, field)));
		}
		return result;
	}
	#end

	static function fail(name:String, what:String, wanted:String, got:String):Void {
		failures++;
		Sys.println('FAIL $name, $what: expected\n$wanted\ngot\n$got');
	}
}
