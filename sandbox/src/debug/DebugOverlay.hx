package debug;

import components.SmallScreens;
import fried.Application;
import fried.Log;
import fried.Time;
import fried.graphics.DrawQueue;
import fried.graphics.Font;
import fried.graphics.Renderer;
import fried.input.Input;
import fried.scene.Component;
import fried.scene.GameObject;
import fried.scene.RectTransform;
import fried.scene.Scene;
import fried.scene.SceneLayer;
import fried.scene.SceneManager;

// The debug overlay: a scene of its own with one document, ui/debug.html. It goes on the screen below the game where there is one, and in a corner of the game's screen where there is not.
class DebugOverlay extends SceneLayer {
	public var refreshInterval:Float;

	var mainRenderer:Renderer;
	var document:DebugDocument;
	var labels:Array<Void->String>;
	var clicks:Array<Void->Void>;
	var owners:Array<Null<Component>>;
	var sceneDetails:Void->Array<String>;
	var detailsOwner:Null<Component>;
	var areSlotsDirty:Bool;
	var isScreenSet:Bool;
	var nextRefresh:Float;
	var framesPerSecond:Int;
	var lastRefreshFrame:Int;
	var lastRefreshTime:Float;

	public function new(scene:Scene, font:Font, mainRenderer:Renderer) {
		super(scene, "Debug overlay");
		this.mainRenderer = mainRenderer;
		refreshInterval = 0.25;
		labels = [];
		clicks = [];
		owners = [];
		sceneDetails = null;
		detailsOwner = null;
		areSlotsDirty = true;
		isScreenSet = false;
		nextRefresh = 0.0;
		framesPerSecond = 0;
		lastRefreshFrame = 0;
		lastRefreshTime = 0.0;
		var object = new GameObject("Debug document", new RectTransform());
		document = object.addComponent(new DebugDocument());
		scene.add(object);
	}

	public function addButton(label:Void->String, onClick:Void->Void):Void {
		if (labels.length == DebugDocument.ACTION_COUNT) {
			Log.warn('The debug overlay has room for ${DebugDocument.ACTION_COUNT} buttons, so one was left out');
			return;
		}
		labels.push(label);
		clicks.push(onClick);
		owners.push(null);
		areSlotsDirty = true;
		nextRefresh = 0.0;
	}

	// A button that belongs to a component, and goes when it does: the component calls removeOwner from its onDestroy().
	public function addSceneButton(owner:Component, label:Void->String, onClick:Void->Void):Void {
		addButton(label, onClick);
		if (owners.length == labels.length) {
			owners[owners.length - 1] = owner;
		}
	}

	public function setSceneDetails(owner:Component, details:Void->Array<String>):Void {
		sceneDetails = details;
		detailsOwner = owner;
	}

	public function removeOwner(owner:Component):Void {
		if (detailsOwner == owner) {
			sceneDetails = null;
			detailsOwner = null;
		}
		var index = labels.length - 1;
		while (index >= 0) {
			if (owners[index] == owner) {
				labels.splice(index, 1);
				clicks.splice(index, 1);
				owners.splice(index, 1);
				areSlotsDirty = true;
			}
			index--;
		}
		nextRefresh = 0.0;
	}

	override function update(delta:Float):Void {
		super.update(delta);
		if (!document.isReady() || Time.elapsedSeconds < nextRefresh) {
			return;
		}
		nextRefresh = Time.elapsedSeconds + refreshInterval;
		if (!isScreenSet) {
			isScreenSet = true;
			SmallScreens.mark(document.root, renderer);
			document.root.classList.toggle("own-screen", renderer != mainRenderer);
		}
		// Averaged over the refresh interval, since one frame's rate jumps around.
		var interval = Time.unscaledElapsedSeconds - lastRefreshTime;
		if (interval > 0) {
			framesPerSecond = Math.round((Time.frameCount - lastRefreshFrame) / interval);
		}
		lastRefreshFrame = Time.frameCount;
		lastRefreshTime = Time.unscaledElapsedSeconds;
		var memory = Application.freeMemoryKb();
		document.show(framesPerSecond, Time.frameCount, DrawQueue.capacity, memory >= 0 ? '$memory KB' : "n/a", SceneManager.activeName);
		showDetails();
		if (areSlotsDirty) {
			areSlotsDirty = false;
			assignSlots();
		}
		for (index in 0...labels.length) {
			document.actions[index].textContent = labels[index]();
		}
	}

	// The buttons are kept in order from the first slot, and the rows with none are hidden.
	function assignSlots():Void {
		for (index in 0...DebugDocument.ACTION_COUNT) {
			var action = document.actions[index];
			var isUsed = index < labels.length;
			action.hidden = !isUsed;
			if (isUsed) {
				var slot = index;
				action.onClick = function() {
					clicks[slot]();
					action.textContent = labels[slot]();
				};
			} else {
				action.onClick = null;
			}
		}
		for (index in 0...document.rows.length) {
			document.rows[index].hidden = index * 2 >= labels.length;
		}
	}

	function showDetails():Void {
		var lines = sceneDetails != null ? sceneDetails() : [];
		for (device in 0...Input.touchDeviceCount) {
			lines.push(describeTouch(device));
		}
		for (index in 0...DebugDocument.DETAIL_COUNT) {
			var detail = document.details[index];
			detail.hidden = index >= lines.length;
			if (index < lines.length) {
				detail.textContent = lines[index];
			}
		}
	}

	function describeTouch(device:Int):String {
		var fingerCount = Input.getTouchCount(device);
		if (fingerCount == 0) {
			return 'touch $device none';
		}
		return 'touch $device ${fingerCount}x, first at ${Input.getTouchX(0, device)}, ${Input.getTouchY(0, device)}';
	}
}
