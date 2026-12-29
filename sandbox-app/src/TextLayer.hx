import fried.Layer;
import fried.graphics.Color;
import fried.graphics.DrawQueue;
import fried.graphics.Font;
import fried.io.Assets;

// A layer that writes lines in the middle of its screen.
class TextLayer extends Layer {
	var font:Null<Font>;

	// Made on first use, since a layer has no renderer until it is pushed.
	function textFont():Font {
		if (font == null) {
			font = Font.from(Assets.engine("NunitoSans.ttf"), renderer.legibleSize(16, 12));
		}
		return font;
	}

	function drawCentered(text:String, y:Float):Void {
		var used = textFont();
		var width = used.measureWidth(text);
		DrawQueue.submitText(1, used, text, (renderer.width - width) / 2, y, width, used.lineHeight, Color.rgb(255, 255, 255));
	}
}
