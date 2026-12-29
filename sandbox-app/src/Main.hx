import fried.App;

// A program with no scenes: a layer of its own on each screen it has.
class Main {
	static function main():Void {
		App.run(() -> new Home(), () -> new TouchHint());
	}
}
