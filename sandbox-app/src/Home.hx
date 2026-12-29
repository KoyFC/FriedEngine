import fried.graphics.Color;
import fried.graphics.DrawQueue;
import fried.graphics.Rect;
import fried.input.Input;
import fried.input.Key;

class Home extends TextLayer {
	var count:Int = 0;
	var box:Rect = new Rect(0, 0, 0, 0);

	public function new() {
		super("Home");
	}

	override function update(delta:Float):Void {
		if (Input.isKeyDown(Key.Space) || Input.isGamepadButtonDown(Input.gamepadAcceptButton) || Input.isTouchDown()) {
			count = Counter.next(count);
		}
	}

	override function draw():Void {
		var lineHeight = textFont().lineHeight;
		box.width = Std.int(renderer.width * 0.8);
		box.height = lineHeight * 4;
		box.x = Std.int((renderer.width - box.width) / 2);
		box.y = Std.int((renderer.height - box.height) / 2);
		DrawQueue.submitFillRect(0, box, Color.rgb(52, 58, 82));
		drawCentered("Fried Engine app", box.y + lineHeight);
		drawCentered('Count: $count', box.y + lineHeight * 2);
	}
}
