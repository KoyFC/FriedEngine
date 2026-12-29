import haxe.Json;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;

// Run from this folder with `haxe test.hxml`. A case is name.yaml, a project.fried, with what it resolves to in name.json, or error-name.yaml with the error in error-name.txt, and each goes through both Haxe and fried_import. A folder of uses/ is a program with the errors compiling it gives in expected.txt, none when it is empty.
class ModuleCasesTest {
	// How many compilers run at once, which is most of the time a case takes.
	static inline var AT_ONCE = 8;

	static var failures = 0;
	static var checked = 0;
	static var work:String;

	static function main() {
		var temporary = Sys.getEnv("TMPDIR");
		// CMake's cache is of one source folder, so each checkout needs a folder of its own.
		var checkout = haxe.crypto.Md5.encode(Sys.getCwd()).substr(0, 8);
		work = haxe.io.Path.join([temporary == null ? "/tmp" : temporary, 'fried-module-cases-$checkout']);
		FileSystem.createDirectory(work);
		var importer = Sys.getEnv("FRIED_IMPORT");
		if (importer == null) {
			importer = buildImporter();
		}

		var files = FileSystem.readDirectory(".").filter(f -> StringTools.endsWith(f, ".yaml"));
		files.sort(Reflect.compare);
		var programs = FileSystem.readDirectory("uses");
		programs.sort(Reflect.compare);
		var started:Array<() -> Void> = [];
		function finish(limit:Int) {
			while (started.length > limit) {
				started.shift()();
			}
		}
		for (file in files) {
			started.push(checkResolution(importer, file));
			finish(AT_ONCE - 1);
		}
		for (program in programs) {
			started.push(checkUses(program));
			finish(AT_ONCE - 1);
		}
		finish(0);
		Sys.println('$checked module cases, $failures failed');
		Sys.exit(failures == 0 ? 0 : 1);
	}

	static function buildImporter():String {
		var build = haxe.io.Path.join([work, "importer"]);
		for (arguments in [["-S", "../fried_import", "-B", build, "-DCMAKE_BUILD_TYPE=Release"], ["--build", build, "--parallel", "8"]]) {
			var result = run("cmake", arguments);
			if (result.code != 0) {
				Sys.println(result.output + result.errors);
				Sys.exit(1);
			}
		}
		return haxe.io.Path.join([build, "fried_import"]);
	}

	static function run(command:String, arguments:Array<String>):{code:Int, output:String, errors:String} {
		return collect(new Process(command, arguments));
	}

	static function collect(process:Process):{code:Int, output:String, errors:String} {
		var output = process.stdout.readAll().toString();
		var errors = process.stderr.readAll().toString();
		var code = process.exitCode();
		process.close();
		return {code: code, output: output, errors: errors};
	}

	static function fail(name:String, side:String, wanted:String, got:String):Void {
		failures++;
		Sys.println('FAIL $name ($side): expected\n$wanted\ngot\n$got');
	}

	// The message of the first line of a compiler's or the importer's output that is about project.fried.
	static function projectError(errors:String):String {
		for (line in errors.split("\n")) {
			var at = line.indexOf("project.fried");
			if (at >= 0) {
				return StringTools.rtrim(line.substr(at));
			}
		}
		return errors;
	}

	// Starts the compiler for a case and returns what reads its result and judges it.
	static function checkResolution(importer:String, file:String):() -> Void {
		var haxeProcess = new Process("haxe", ["-cp", "../../src", "-cp", ".", "-D", 'fried-project=$file', "-main", "ResolveProbe", "--interp"]);
		return () -> judgeResolution(importer, file, collect(haxeProcess));
	}

	static function judgeResolution(importer:String, file:String, haxeRun:{code:Int, output:String, errors:String}):Void {
		checked++;
		var name = file.substr(0, file.length - 5);
		var json = haxe.io.Path.join([work, "project.json"]);
		var importRun = run(importer, ["--project-json", file, json, "../../modules.json"]);
		if (StringTools.startsWith(name, "error-")) {
			var wanted = StringTools.rtrim(File.getContent('$name.txt'));
			for (side in [{name: "haxe", result: haxeRun}, {name: "fried_import", result: importRun}]) {
				var got = side.result.code == 0 ? "no error" : projectError(side.result.errors);
				if (got != wanted) {
					fail(name, side.name, wanted, got);
				}
			}
			return;
		}
		var wanted:Dynamic = Json.parse(File.getContent('$name.json'));
		if (haxeRun.code != 0 || !YamlCorpusTest.same(Json.parse(haxeRun.output), wanted)) {
			fail(name, "haxe", Json.stringify(wanted), haxeRun.output + haxeRun.errors);
		}
		if (importRun.code != 0) {
			fail(name, "fried_import", Json.stringify(wanted), importRun.errors);
			return;
		}
		var profiles:Dynamic = Json.parse(File.getContent(json)).platforms;
		var resolved:Dynamic = {};
		for (platform in Reflect.fields(profiles)) {
			Reflect.setField(resolved, platform, Reflect.field(profiles, platform).modules);
		}
		if (!YamlCorpusTest.same(resolved, wanted)) {
			fail(name, "fried_import", Json.stringify(wanted), Json.stringify(resolved));
		}
	}

	// Each error as "File.hx:line: message", or the message alone for one of the whole program.
	static function checkUses(program:String):() -> Void {
		var directory = 'uses/$program';
		var main = program == "app-entry" ? "fried.Entry" : "Main";
		var process = new Process("haxe", [
			"-cp", "../../src", "-cp", directory, "-D", 'fried-project=$directory/project.fried', "-main", main, "-cpp",
			haxe.io.Path.join([work, "cpp", program]), "-D", "no-compilation", "-dce", "full", "--no-output"
		]);
		return () -> judgeUses(program, collect(process));
	}

	static function judgeUses(program:String, result:{code:Int, output:String, errors:String}):Void {
		checked++;
		var pattern = ~/([A-Za-z]+\.hx):([0-9]+): [^:]*characters? [-0-9]+ : (.*)$/;
		var got = [];
		for (line in result.errors.split("\n")) {
			if (pattern.match(line)) {
				got.push('${pattern.matched(1)}:${pattern.matched(2)}: ${pattern.matched(3)}');
			} else if (StringTools.startsWith(line, "project.fried")) {
				got.push(StringTools.rtrim(line));
			}
		}
		got.sort(Reflect.compare);
		var wanted = File.getContent('uses/$program/expected.txt').split("\n").filter(line -> line != "");
		wanted.sort(Reflect.compare);
		if (got.join("\n") != wanted.join("\n") || (result.code == 0) != (wanted.length == 0)) {
			fail(program, "haxe", wanted.join("\n"), got.join("\n") + "\n" + result.errors);
		}
	}
}
