package debug;

import fried.ui.UIButton;
import fried.ui.UIDocument;
import fried.ui.UIElement;

// The debug overlay of ui/debug.html: the numbers it shows, six lines of detail and eight buttons, which DebugOverlay fills.
@:ui("ui/debug.html")
class DebugDocument extends UIDocument {
	public static inline var DETAIL_COUNT = 6;
	public static inline var ACTION_COUNT = 8;

	var fps:Int = 0;
	var frame:Int = 0;
	var queue:Int = 0;
	var heap:String = "";
	var sceneName:String = "";

	public var details(default, null):Array<UIElement>;
	public var actions(default, null):Array<UIButton>;
	public var rows(default, null):Array<UIElement>;

	public function new() {
		super();
		focusOnReady = false;
		details = [];
		actions = [];
		rows = [];
	}

	override function start():Void {
		super.start();
		details = [detail0, detail1, detail2, detail3, detail4, detail5];
		actions = [action0, action1, action2, action3, action4, action5, action6, action7];
		rows = [row0, row1, row2, row3];
		for (action in actions) {
			action.focusable = false;
		}
	}

	public function isReady():Bool {
		return actions.length == ACTION_COUNT;
	}

	public function show(fps:Int, frame:Int, queue:Int, heap:String, sceneName:String):Void {
		this.fps = fps;
		this.frame = frame;
		this.queue = queue;
		this.heap = heap;
		this.sceneName = sceneName;
	}
}
