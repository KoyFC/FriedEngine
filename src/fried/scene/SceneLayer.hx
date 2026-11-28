package fried.scene;

import fried.Layer;
import fried.input.InputEvent;

// Draws a scene on a renderer and gives it that renderer's input. A scene on a console with two screens has a layer on each screen's renderer, and only the layer of the top one runs it.
class SceneLayer extends Layer {
	public var scene(default, null):Scene;

	public var screen(default, null):Screen;

	public function new(scene:Scene, ?name:String, screen:Screen = Screen.Top) {
		super(name == null ? scene.name : name);
		this.scene = scene;
		this.screen = screen;
	}

	override function update(delta:Float):Void {
		setView();
		if (screen == Screen.Top) {
			scene.update(delta);
		}
	}

	override function fixedUpdate(delta:Float):Void {
		if (screen == Screen.Top) {
			scene.fixedUpdate(delta);
		}
	}

	override function draw():Void {
		setView();
		scene.draw(renderer, screen);
	}

	override function onEvent(event:InputEvent):Void {
		setView();
		scene.propagateEvent(event, screen);
	}

	function setView():Void {
		if (screen == Screen.Top) {
			scene.setView(renderer.width, renderer.height);
		} else {
			scene.setBottomView(renderer.width, renderer.height);
		}
	}
}
