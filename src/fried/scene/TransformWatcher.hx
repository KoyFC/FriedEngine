package fried.scene;

// What a Transform2D tells that its place in the world changed, such as a collider.
interface TransformWatcher {
	function moved():Void;
}
