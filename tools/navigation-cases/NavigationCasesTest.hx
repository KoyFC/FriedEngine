import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;

using StringTools;

// Run from this folder with `haxe test.hxml`. native/ is built and run, which checks the bake and the queries of native/modules/recast. A case is a folder with an asset root in assets/, which fried_import imports with the modules of modules.json (Jolt and Recast when it has none), and in expected.txt what that prints, the .navmesh files it writes and the path of each line of queries.txt: a scene, a start and a target. A case named error-* must fail. `-D accept` writes what is got as what is expected, to be read before it is committed.
class NavigationCasesTest {
	static inline var MODULES = '{"platform": "pc", "active": {"scenes": "native", "physics3d": "jolt", "navigation3d": "recast"}}';

	static var failures = 0;
	static var work:String;
	static var test:String;
	static var importer:String;

	static function main() {
		var temporary = Sys.getEnv("TMPDIR");
		var checkout = haxe.crypto.Md5.encode(Sys.getCwd()).substr(0, 8);
		work = Path.join([temporary == null ? "/tmp" : temporary, 'fried-navigation-cases-$checkout']);
		FileSystem.createDirectory(work);
		test = Path.join([build("native", Path.join([work, "native"]), []), "navigation_test"]);
		importer = Path.join([build("../fried_import", Path.join([work, "importer"]), ["-DFRIED_IMPORT_RECAST=ON"]), "fried_import"]);
		if (Sys.command(test, []) != 0) {
			failures++;
		}

		var cases = FileSystem.readDirectory(".").filter(name -> FileSystem.exists('$name/assets'));
		cases.sort(Reflect.compare);
		for (name in cases) {
			check(name);
		}
		checkRemaking("prefab");
		Sys.println('${cases.length} navigation cases, $failures failed');
		Sys.exit(failures == 0 ? 0 : 1);
	}

	static function check(name:String):Void {
		var out = Path.join([work, "out", name]);
		remove(out);
		var modules = Path.join([work, '$name.modules.json']);
		File.saveContent(modules, FileSystem.exists('$name/modules.json') ? File.getContent('$name/modules.json') : MODULES);
		var run = importAssets('$name/assets', out, modules);
		var got = run.log.replace('$name/', "").replace(out, "out");
		if (run.isFailed != name.startsWith("error-")) {
			got += run.isFailed ? "the import failed\n" : "the import did not fail\n";
		}
		for (file in navmeshes(out, "")) {
			got += 'wrote $file\n';
		}
		if (FileSystem.exists('$name/queries.txt')) {
			for (line in File.getContent('$name/queries.txt').split("\n").filter(line -> line != "")) {
				var parts = line.split(" ");
				var file = Path.join([out, "scenes", parts.shift() + ".navmesh"]);
				got += '$line: ' + read(test, ["query", file].concat(parts)).log;
			}
		}
		var wanted = FileSystem.exists('$name/expected.txt') ? File.getContent('$name/expected.txt') : "";
		if (got != wanted) {
			#if accept
			File.saveContent('$name/expected.txt', got);
			#else
			failures++;
			Sys.println('FAIL $name: expected\n$wanted\ngot\n$got');
			#end
		}
	}

	// A change of an instanced scene alone remakes the file, nothing changed leaves it alone, and turning the module off takes it away.
	static function checkRemaking(name:String):Void {
		var assets = Path.join([work, "remake", "assets"]);
		var out = Path.join([work, "remake", "out"]);
		remove(Path.join([work, "remake"]));
		FileSystem.createDirectory(assets + "/scenes");
		for (file in FileSystem.readDirectory('$name/assets/scenes')) {
			File.copy('$name/assets/scenes/$file', '$assets/scenes/$file');
		}
		var on = Path.join([work, "on.json"]);
		var off = Path.join([work, "off.json"]);
		File.saveContent(on, MODULES);
		File.saveContent(off, MODULES.replace('"recast"', '"none"'));
		var file = out + "/scenes/main.navmesh";
		var bytes = () -> FileSystem.exists(file) ? File.getBytes(file).toHex() : "";
		importAssets(assets, out, on);
		var first = bytes();
		var time = FileSystem.stat(file).mtime.getTime();
		Sys.sleep(1.1);
		importAssets(assets, out, on);
		expect(first != "" && bytes() == first && FileSystem.stat(file).mtime.getTime() == time, "an unchanged scene keeps its file");
		var prefab = '$assets/scenes/tile.scene.yaml';
		File.saveContent(prefab, File.getContent(prefab).replace("sizeZ: 4", "sizeZ: 6"));
		importAssets(assets, out, on);
		expect(bytes() != "" && bytes() != first, "a changed prefab remakes the file");
		importAssets(assets, out, off);
		expect(!FileSystem.exists(file), "the module off removes the file");
		importAssets(assets, out, on);
		expect(FileSystem.exists(file), "the module on writes it again");
	}

	static function expect(isRight:Bool, what:String):Void {
		if (!isRight) {
			failures++;
			Sys.println('FAIL $what');
		}
	}

	static function importAssets(assets:String, out:String, modules:String):{isFailed:Bool, log:String} {
		return read(importer, ["--platform", "pc", "--in", assets, "--out", out, "--modules", modules, "--modules-manifest", "../../modules.json"]);
	}

	static function read(program:String, arguments:Array<String>):{isFailed:Bool, log:String} {
		var process = new Process(program, arguments);
		var output = process.stdout.readAll().toString();
		var log = output + process.stderr.readAll().toString();
		var code = process.exitCode();
		process.close();
		return {isFailed: code != 0, log: log};
	}

	static function navmeshes(directory:String, prefix:String):Array<String> {
		var found = [];
		if (FileSystem.exists(directory)) {
			for (name in FileSystem.readDirectory(directory)) {
				var path = '$directory/$name';
				if (FileSystem.isDirectory(path)) {
					found = found.concat(navmeshes(path, '$prefix$name/'));
				} else if (name.endsWith(".navmesh")) {
					found.push(prefix + name);
				}
			}
		}
		found.sort(Reflect.compare);
		return found;
	}

	static function remove(path:String):Void {
		if (!FileSystem.exists(path)) {
			return;
		}
		if (FileSystem.isDirectory(path)) {
			for (name in FileSystem.readDirectory(path)) {
				remove('$path/$name');
			}
			FileSystem.deleteDirectory(path);
		} else {
			FileSystem.deleteFile(path);
		}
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
