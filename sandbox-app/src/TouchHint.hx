// What the bottom screen shows: its touches are counted by Home.
class TouchHint extends TextLayer {
	public function new() {
		super("TouchHint");
	}

	override function draw():Void {
		drawCentered("Touch to count", (renderer.height - textFont().lineHeight) / 2);
	}
}
