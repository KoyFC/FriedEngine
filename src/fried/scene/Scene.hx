package fried.scene;

import fried.graphics.DrawQueue;
import fried.graphics.Renderer;
import fried.input.InputEvent;
import haxe.ds.ArraySort;

// What a Canvas holds for the frame: the drawing and input hooks of its subtree.
private class CanvasBucket {
	public var canvas:Canvas;
	public var drawList:Array<Component> = [];
	public var eventTree:Array<Component> = [];
	public var eventList:Array<Component> = [];

	public function new(canvas:Canvas) {
		this.canvas = canvas;
	}
}

// A tree of game objects and the lists a frame runs through. The lists hold only the components whose class overrides the hook, in tree order, and are filled again only when the tree changed, so a frame never walks the tree.
@:allow(fried.scene)
class Scene {
	public static inline var CANVAS_SLOTS:Int = DrawQueue.LAYER_SLOTS;

	public var name:String;

	// The asset path of the file it was loaded from, without its suffix, or null for a scene made otherwise. What is imported beside the file is found by it.
	public var file(default, null):Null<String>;

	public var camera(default, set):Null<Camera>;

	// What the scene's meshes are drawn through. A scene has a camera or a camera3D, and two scenes loaded together give a game both.
	public var camera3D(get, set):Null<Camera3D>;

	// What the world is drawn through on the bottom screen of a console with two, the first camera of the scene that is set to it, which a scene that does not have one does not draw the world on it for.
	public var bottomCamera:Null<Camera>;

	// The size of the bottom screen, which what is laid out under a canvas set to it follows. Zero until a layer of that screen has given one.
	public var bottomWidth(default, null):Int;
	public var bottomHeight(default, null):Int;

	#if fried_editor
	// The editor's 3D view leaves out what is drawn flat, and its 2D view leaves out the meshes.
	public var isFlatHidden:Bool = false;

	public var isMeshesHidden:Bool = false;

	// The editor's scene view draws what is under a canvas layer through the camera, where it sits in the world, so it can be seen and picked.
	public var isCanvasInWorld:Bool = false;
	#end

	public var objectCount(default, null):Int;

	// The size of the view the scene is drawn to, which a node reads instead of holding the renderer. Zero until the scene has been given one.
	public var viewWidth(default, null):Int;
	public var viewHeight(default, null):Int;

	// Every object of the scene sits under this one, which is never drawn or updated.
	public var root(default, null):Transform;

	@:allow(fried.scene.CanvasItem)
	var isEventOrderDirty:Bool;

	var byId:Map<String, GameObject>;
	var updateList:Array<Component>;
	var fixedUpdateList:Array<Component>;
	var steppers:Array<SceneStepper>;

	// The one addFirstStepper was given, kept so that asking for it does not search the steppers.
	var firstStepper:Null<SceneStepper>;
	var drawList:Array<Component>;
	var meshList:Array<Component>;
	var lightList:Array<Component>;
	var meshDrawer:Null<MeshDrawer>;

	// What camera3D reads, held as a component for the reason MeshDrawer takes them.
	var view3D:Null<Component>;
	var eventTree:Array<Component>;
	var eventList:Array<Component>;
	var canvasBuckets:Array<CanvasBucket>;
	var areListsDirty:Bool;

	// Goes up whenever an object or a component enters or leaves the tree, for what keeps a list of its own to fill it again.
	var treeVersion:Int;

	public function new(name:String = "Scene") {
		SceneHost.install();
		this.name = name;
		viewWidth = 0;
		viewHeight = 0;
		bottomWidth = 0;
		bottomHeight = 0;
		objectCount = 0;
		byId = new Map();
		updateList = [];
		fixedUpdateList = [];
		drawList = [];
		meshList = [];
		lightList = [];
		eventTree = [];
		eventList = [];
		canvasBuckets = [];
		steppers = [];
		areListsDirty = false;
		treeVersion = 0;
		isEventOrderDirty = false;
		var rootObject = new GameObject("Root");
		root = rootObject.transform;
		rootObject.enterScene(this);
	}

	function set_camera(value:Null<Camera>):Null<Camera> {
		if (camera != null) {
			camera.viewScene = null;
		}
		camera = value;
		if (value != null) {
			value.viewScene = this;
		}
		return value;
	}

	inline function get_camera3D():Null<Camera3D> {
		return cast view3D;
	}

	inline function set_camera3D(value:Null<Camera3D>):Null<Camera3D> {
		view3D = value;
		return value;
	}

	@:allow(fried.scene.SceneLayer)
	@:allow(fried.scene.serialization.SceneLoader)
	@:allow(fried.editor.EditorPlayer)
	function setView(width:Int, height:Int):Void {
		if (width == viewWidth && height == viewHeight) {
			return;
		}
		viewWidth = width;
		viewHeight = height;
		notifyView(root);
	}

	@:allow(fried.scene.SceneLayer)
	function setBottomView(width:Int, height:Int):Void {
		if (width == bottomWidth && height == bottomHeight) {
			return;
		}
		bottomWidth = width;
		bottomHeight = height;
		notifyView(root);
	}

	// Finds the camera that draws the bottom screen. Run once the scene is loaded, and again when its cameras change.
	public function assignScreenCameras():Void {
		bottomCamera = findBottomCamera(root);
	}

	function findBottomCamera(node:Transform):Null<Camera> {
		var found = node.gameObject.getComponent(Camera);
		if (found != null && found.screen == Screen.Bottom) {
			return found;
		}
		for (child in node.children) {
			found = findBottomCamera(child);
			if (found != null) {
				return found;
			}
		}
		return null;
	}

	// Whether anything of the scene is drawn on a screen, which is what tells a game that it needs that screen.
	public function usesScreen(screen:Screen):Bool {
		if (areListsDirty) {
			rebuildLists();
		}
		if (screen == Screen.Top) {
			return true;
		}
		if (bottomCamera != null) {
			return true;
		}
		for (bucket in canvasBuckets) {
			if (bucket.canvas.screen == screen) {
				return true;
			}
		}
		return false;
	}

	function notifyView(node:Transform):Void {
		for (child in node.children) {
			child.viewChanged();
			notifyView(child);
		}
	}

	public function add(object:GameObject):GameObject {
		object.transform.setParent(root);
		return object;
	}

	public function remove(object:GameObject):Void {
		if (object.scene == this && object.transform.parent != null) {
			object.transform.setParent(null);
		}
	}

	public function findById(id:String):Null<GameObject> {
		return byId.get(id);
	}

	// The component of the object with that id, as the class a caller expects, which fails loudly when the scene has no such object or it has no such component.
	public function getById<T:Component>(id:String, type:Class<T>):T {
		var object = byId.get(id);
		if (object == null) {
			throw 'The scene $name has no object "$id".';
		}
		var typed = object.getComponent(type);
		if (typed == null) {
			throw 'The object "$id" of the scene $name has no ${Type.getClassName(type)}.';
		}
		return typed;
	}

	// Names are not unique, so this is the first match in tree order.
	public function findByName(name:String):Null<GameObject> {
		return search(root, name);
	}

	function search(node:Transform, name:String):Null<GameObject> {
		for (child in node.children) {
			if (child.gameObject.name == name) {
				return child.gameObject;
			}
			var found = search(child, name);
			if (found != null) {
				return found;
			}
		}
		return null;
	}

	@:allow(fried.scene.GameObject)
	function register(node:GameObject):Void {
		if (node.id != "" && node.scopeOwner == null) {
			byId.set(node.id, node);
		}
		objectCount++;
		areListsDirty = true;
		treeVersion++;
	}

	@:allow(fried.scene.GameObject)
	function unregister(node:GameObject):Void {
		if (node.id != "" && node.scopeOwner == null && byId.get(node.id) == node) {
			byId.remove(node.id);
		}
		objectCount--;
		areListsDirty = true;
		treeVersion++;
	}

	function rebuildLists():Void {
		updateList.resize(0);
		fixedUpdateList.resize(0);
		drawList.resize(0);
		meshList.resize(0);
		lightList.resize(0);
		eventTree.resize(0);
		canvasBuckets.resize(0);
		collect(root, null);
		if (canvasBuckets.length >= CANVAS_SLOTS) {
			throw 'The scene $name has ${canvasBuckets.length} canvas layers, and a scene holds at most ${CANVAS_SLOTS - 1}.';
		}
		ArraySort.sort(canvasBuckets, byCanvasLayer);
		areListsDirty = false;
		isEventOrderDirty = true;
	}

	function collect(node:Transform, bucket:Null<CanvasBucket>):Void {
		for (component in node.gameObject.components) {
			var flags = component.hooks;
			if (flags == 0) {
				continue;
			}
			if ((flags & Component.CANVAS) != 0) {
				bucket = new CanvasBucket(cast component);
				canvasBuckets.push(bucket);
			}
			if ((flags & Component.UPDATE) != 0) {
				updateList.push(component);
			}
			if ((flags & Component.DRAW) != 0) {
				(bucket != null ? bucket.drawList : drawList).push(component);
			}
			if ((flags & Component.EVENT) != 0) {
				(bucket != null ? bucket.eventTree : eventTree).push(component);
			}
			if ((flags & Component.FIXED_UPDATE) != 0) {
				fixedUpdateList.push(component);
			}
			if ((flags & Component.MESH) != 0) {
				meshList.push(component);
			}
			if ((flags & Component.LIGHT) != 0) {
				lightList.push(component);
			}
		}
		for (child in node.children) {
			collect(child, bucket);
		}
	}

	public function update(delta:Float):Void {
		if (areListsDirty) {
			rebuildLists();
		}
		var list = updateList;
		var count = list.length;
		var index = 0;
		while (index < count) {
			var node = list[index];
			if (node.isOn) {
				node.update(delta);
			}
			index++;
		}
	}

	public function fixedUpdate(delta:Float):Void {
		if (areListsDirty) {
			rebuildLists();
		}
		var list = fixedUpdateList;
		var count = list.length;
		var index = 0;
		while (index < count) {
			var node = list[index];
			if (node.isOn) {
				node.fixedUpdate(delta);
			}
			index++;
		}
		// The place of each is looked up again after it steps, since one that runs first may be added while stepping.
		var next = 0;
		while (next < steppers.length) {
			var stepper = steppers[next];
			stepper.step(delta);
			next = steppers.indexOf(stepper) + 1;
		}
	}

	// Adds what a module steps with the scene, such as the world of a physics backend.
	public function addStepper(stepper:SceneStepper):Void {
		steppers.push(stepper);
	}

	// Adds one that steps before the ones the scene already has.
	@:allow(fried.physics2d.SceneBodies2D)
	function addFirstStepper(stepper:SceneStepper):Void {
		firstStepper = stepper;
		steppers.unshift(stepper);
	}

	public function findStepper<T:SceneStepper>(type:Class<T>):Null<T> {
		for (stepper in steppers) {
			var found = Std.downcast(stepper, type);
			if (found != null) {
				return found;
			}
		}
		return null;
	}

	public function draw(renderer:Renderer, screen:Screen = Screen.Top):Void {
		if (areListsDirty) {
			rebuildLists();
		}
		DrawQueue.currentRenderTarget = renderer;
		var isTop = screen == Screen.Top;
		var view = isTop ? camera : bottomCamera;
		if (view != null) {
			view.updateView();
		}
		DrawQueue.currentCamera = view != null ? view.view : null;
		if (view != null || isTop) {
			var list = drawList;
			var count = list.length;
			var index = 0;
			while (index < count) {
				var node = list[index];
				if (node.isOn) {
					#if fried_editor
					if (isFlatHidden && !node.gameObject.transform.isPlaced3D()) {
						index++;
						continue;
					}
					#end
					node.draw();
				}
				index++;
			}
		}
		#if fried_editor
		if (!isMeshesHidden) {
		#end
			if (isTop && view3D != null && view3D.isOn && meshList.length > 0 && meshDrawer != null) {
				var camera2D = DrawQueue.currentCamera;
				DrawQueue.currentCamera = null;
				meshDrawer.draw(view3D, lightList, meshList, renderer.width, renderer.height);
				DrawQueue.currentCamera = camera2D;
			}
		#if fried_editor
		}
		#end
		if (canvasBuckets.length > 0) {
			drawCanvasLayers(screen, view);
		}
	}

	// Each canvas layer draws after the world and the meshes, in screen space, in a draw order slot of its own.
	function drawCanvasLayers(screen:Screen, view:Null<Camera>):Void {
		var world = DrawQueue.currentLayerIndex;
		var slot = 1;
		for (bucket in canvasBuckets) {
			if (!bucket.canvas.isOn || bucket.canvas.screen != screen) {
				continue;
			}
			DrawQueue.currentLayerIndex = world + slot;
			slot++;
			#if fried_editor
			DrawQueue.currentCamera = isCanvasInWorld && view != null ? view.view : null;
			#else
			DrawQueue.currentCamera = null;
			#end
			for (node in bucket.drawList) {
				if (node.isOn) {
					#if fried_editor
					if (isFlatHidden && !node.gameObject.transform.isPlaced3D()) {
						continue;
					}
					#end
					node.draw();
				}
			}
		}
		DrawQueue.currentLayerIndex = world;
		DrawQueue.currentCamera = view != null ? view.view : null;
	}

	// Top first, the reverse of the order things are drawn in, and a higher priority before a lower one.
	public function propagateEvent(event:InputEvent, screen:Screen = Screen.Top):Void {
		if (areListsDirty) {
			rebuildLists();
		}
		if (isEventOrderDirty) {
			orderEvents(eventTree, eventList);
			for (bucket in canvasBuckets) {
				orderEvents(bucket.eventTree, bucket.eventList);
			}
			isEventOrderDirty = false;
		}
		var bucketIndex = canvasBuckets.length - 1;
		while (bucketIndex >= 0 && !event.handled) {
			var bucket = canvasBuckets[bucketIndex];
			if (bucket.canvas.isOn && bucket.canvas.screen == screen) {
				dispatch(bucket.eventList, event);
			}
			bucketIndex--;
		}
		if (!event.handled && (screen == Screen.Top || bottomCamera != null)) {
			dispatch(eventList, event);
		}
	}

	function dispatch(list:Array<Component>, event:InputEvent):Void {
		var count = list.length;
		var index = 0;
		while (index < count) {
			if (event.handled) {
				break;
			}
			var node = list[index];
			if (node.isOn) {
				node.onEvent(event);
			}
			index++;
		}
	}

	function orderEvents(tree:Array<Component>, list:Array<Component>):Void {
		list.resize(0);
		var index = tree.length - 1;
		while (index >= 0) {
			list.push(tree[index]);
			index--;
		}
		ArraySort.sort(list, byPriorityDescending);
	}

	public function destroy():Void {
		for (child in root.children.copy()) {
			child.setParent(null);
			child.gameObject.destroyTree();
		}
		camera = null;
		view3D = null;
		bottomCamera = null;
		for (stepper in steppers) {
			stepper.dispose();
		}
		steppers.resize(0);
		firstStepper = null;
	}

	static function byCanvasLayer(first:CanvasBucket, second:CanvasBucket):Int {
		return first.canvas.layer - second.canvas.layer;
	}

	static function byPriorityDescending(first:Component, second:Component):Int {
		return second.sortPriority() - first.sortPriority();
	}
}
