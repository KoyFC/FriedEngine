import fried.Application;

class Panel extends fried.scene.Component {}

class Main {
	static var shown:Null<fried.scene.Scene>;

	static function main():Void {
		Application.init();
		new Panel();
		helpers.Jukebox.stop();
		var shape = fried.physics2d.ShapeType.Circle;
		trace(shape);
	}
}
