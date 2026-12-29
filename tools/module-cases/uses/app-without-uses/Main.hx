import fried.Application;

class Main {
	static function main():Void {
		Application.init();
		Application.run(function(delta) {});
		Application.shutdown();
	}
}
