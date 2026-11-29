package components;

import fried.graphics.Renderer;
import fried.ui.UIElement;

// Where the display shrinks the game, as a fixed height does on the DS, 14 pixels of text are too small to read, so the document's `small` class sets larger sizes.
class SmallScreens {
	static inline var SMALLEST_READABLE = 8;

	public static function mark(root:UIElement, renderer:Renderer):Void {
		root.classList.toggle("small", renderer.pixelScale * 14 < SMALLEST_READABLE);
	}
}
