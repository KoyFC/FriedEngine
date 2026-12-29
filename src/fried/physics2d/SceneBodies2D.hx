package fried.physics2d;

import fried.scene.Component;
import fried.scene.Scene;
import fried.scene.SceneStepper;
import fried.scene.Transform;

// The bodies and colliders of a scene, in tree order: it moves the bodies in each fixed step, before the other steppers, and finds the colliders Physics2D asks about. A scene has one only once a Body2D or a Collider2D enters it, so a game with neither builds none of this.
@:access(fried.scene)
@:allow(fried.physics2d)
class SceneBodies2D implements SceneStepper {
	final scene:Scene;
	var bodyList:Array<Body2D> = [];
	var colliders:Array<Collider2D> = [];
	var colliderGrid:ColliderGrid = new ColliderGrid();

	// The scene's treeVersion that the two lists were filled at, and the one the grid was built at, which only a query needs.
	var listVersion:Int = -1;
	var gridVersion:Int = -1;

	function new(scene:Scene) {
		this.scene = scene;
	}

	// The one of the scene, made now if it has none.
	public static function of(scene:Scene):SceneBodies2D {
		var found = find(scene);
		if (found == null) {
			found = new SceneBodies2D(scene);
			scene.addFirstStepper(found);
		}
		return found;
	}

	public static function find(scene:Scene):Null<SceneBodies2D> {
		return cast scene.firstStepper;
	}

	// Every collider of the scene, in tree order, for Physics2D to test. Whether each is active is for the caller. It is kept apart from the lists of the frame, which are never rebuilt while a phase is running, as a node asking Physics2D a question in its update is common.
	public function activeColliders():Array<Collider2D> {
		if (gridVersion != scene.treeVersion) {
			refreshLists();
			colliderGrid.rebuild(colliders);
			gridVersion = scene.treeVersion;
		}
		return colliders;
	}

	// The colliders that may touch a box, in the units of a collider's box and in no order, each once. A collider that moved or changed size earlier in the frame is where it is now.
	function colliderCandidates(left:Int, top:Int, right:Int, bottom:Int):Array<Collider2D> {
		if (gridVersion != scene.treeVersion) {
			activeColliders();
		}
		return colliderGrid.collect(left, top, right, bottom);
	}

	// How many colliders have a box that overlaps this one, ascending in tree order and with no regard to whether they are active, written to the grid's indices, which index colliders. A collider that moved or changed size earlier in the frame is where it is now.
	function colliderOverlaps(left:Int, top:Int, right:Int, bottom:Int):Int {
		if (gridVersion != scene.treeVersion) {
			activeColliders();
		}
		return colliderGrid.overlapping(left, top, right, bottom);
	}

	function colliderMoved(collider:Collider2D):Void {
		if (gridVersion == scene.treeVersion) {
			colliderGrid.queue(collider);
		}
	}

	// Moves every body by its velocity once the fixed updates have set them. A body that is switched off does not move, and one that moved earlier is an obstacle to the ones after it.
	public function step(delta:Float):Void {
		refreshLists();
		var list = bodyList;
		var count = list.length;
		var index = 0;
		while (index < count) {
			var body = list[index];
			if (body.isOn) {
				body.step(delta);
			}
			index++;
		}
	}

	public function dispose():Void {
		colliderGrid.dispose();
		bodyList.resize(0);
		colliders.resize(0);
	}

	function refreshLists():Void {
		if (listVersion == scene.treeVersion) {
			return;
		}
		bodyList.resize(0);
		colliders.resize(0);
		collect(scene.root);
		listVersion = scene.treeVersion;
	}

	function collect(node:Transform):Void {
		for (component in node.gameObject.components) {
			if ((component.hooks & Component.BODY) != 0) {
				bodyList.push(cast component);
			}
			if ((component.hooks & Component.COLLIDER) != 0) {
				colliders.push(cast component);
			}
		}
		for (child in node.children) {
			collect(child);
		}
	}
}
