import fried.Layer;
import fried.graphics.Color;
import fried.graphics.DrawQueue;
import fried.graphics.Font;
import fried.graphics.Rect;
import fried.input.Input;
import fried.input.Key;
import fried.io.Assets;

class Home extends Layer {
	var font:Null<Font>;
	var count:Int = 0;
	var box:Rect = new Rect(0, 0, 0, 0);

	public function new() {
		super("Home");
	}

	override function update(delta:Float):Void {
		if (Input.isKeyDown(Key.Space) || Input.isGamepadButtonDown(Input.gamepadAcceptButton) || Input.isTouchDown()) {
			count++;
		}
	}

	override function draw():Void {
		if (font == null) {
			font = Font.from(Assets.engine("NunitoSans.ttf"), renderer.legibleSize(16, 12));
		}
		box.width = Std.int(renderer.width * 0.8);
		box.height = font.lineHeight * 4;
		box.x = Std.int((renderer.width - box.width) / 2);
		box.y = Std.int((renderer.height - box.height) / 2);
		DrawQueue.submitFillRect(0, box, Color.rgb(52, 58, 82));
		drawCentered("Fried Engine app", box.y + font.lineHeight);
		drawCentered('Count: $count', box.y + font.lineHeight * 2);
	}

	function drawCentered(text:String, y:Float):Void {
		var width = font.measureWidth(text);
		DrawQueue.submitText(1, font, text, (renderer.width - width) / 2, y, width, font.lineHeight, Color.rgb(255, 255, 255));
	}
}
